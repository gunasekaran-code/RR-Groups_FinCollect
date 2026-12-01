<?php
// Handles login (email/password -> JWT) and the current-user lookup.

class AuthController extends Controller
{
    public function handle(string $action): void
    {
        match ($action) {
            'login'          => $this->login(),
            'me'             => $this->me(),
            'update_profile' => $this->updateProfile(),
            'request_otp'    => $this->requestOtp(),
            'verify_otp'     => $this->verifyOtp(),
            'reset_password' => $this->resetPassword(),
            default          => json_error('Unknown action', 404),
        };
    }

    private static function clean($v): ?string
    {
        $v = is_string($v) ? trim($v) : '';
        return $v === '' ? null : $v;
    }

    /**
     * Self-service update of the authenticated user's own profile row.
     * Allows editing contact/KYC fields and (with the current password) the
     * email and password. Never lets a user change their own role or status.
     */
    private function updateProfile(): void
    {
        if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
            json_error('Method not allowed', 405);
        }
        $claims = $this->requireAuth();
        $id = $claims['sub'] ?? '';
        $current = Profile::firstRaw(' WHERE id = ?', [$id]);
        if (!$current) json_error('User not found', 404);

        $b = $this->body();
        $data = [];

        if (array_key_exists('full_name', $b)) {
            $fn = self::clean($b['full_name']);
            if (!$fn) json_error('Full name cannot be empty', 400);
            $data['full_name'] = $fn;
        }
        foreach (['mobile', 'avatar_url'] as $f) {
            if (array_key_exists($f, $b)) $data[$f] = self::clean($b[$f]);
        }

        // Address, occupation, Aadhaar and PAN exist on BOTH `profiles` and
        // `customers`, and for a customer only the second copy is real: it is
        // what the admin fills in, what the customer directory and the loan
        // application form draw, and what the office has actually verified.
        // The profile columns were a second copy that nothing filled, so a
        // customer opening My Profile saw four empty boxes beside an admin
        // screen showing their address, Aadhaar and PAN in full.
        //
        // So for a linked customer the customer row is the source of truth and
        // is written first; the profile columns are kept in step behind it so
        // that anything still reading them is not left stale.
        $linkedCustomerId = ($current['role'] ?? '') === 'customer'
            ? (self::clean($current['customer_id'] ?? null))
            : null;

        // Aadhaar and PAN are the business's record of who it lent to, checked
        // against documents held on file. A customer editing their own is not
        // a correction, it is a different person — so this route does not
        // accept them for a linked customer, and My Profile shows them
        // read-only. An admin changes them on the customer record.
        $selfEditable = $linkedCustomerId ? ['address', 'occupation'] : ['address', 'occupation', 'aadhaar', 'pan'];
        foreach ($selfEditable as $f) {
            if (array_key_exists($f, $b)) $data[$f] = self::clean($b[$f]);
        }

        if ($linkedCustomerId) {
            $onCustomer = [];
            foreach (['address', 'occupation'] as $f) {
                if (array_key_exists($f, $b)) $onCustomer[$f] = self::clean($b[$f]);
            }
            if (array_key_exists('full_name', $b) && isset($data['full_name'])) {
                $onCustomer['full_name'] = $data['full_name'];
            }
            if (array_key_exists('mobile', $b)) $onCustomer['mobile'] = $data['mobile'] ?? null;
            if ($onCustomer) {
                Customer::updateWhere($onCustomer, ' WHERE id = ?', [$linkedCustomerId]);
            }
        }

        // Email or password changes require verifying the current password.
        $wantsEmail = array_key_exists('email', $b)
            && strtolower((string)(self::clean($b['email']) ?? '')) !== strtolower((string)($current['email'] ?? ''));
        $wantsPassword = !empty($b['new_password']);

        if ($wantsEmail || $wantsPassword) {
            $currentPassword = (string)($b['current_password'] ?? '');
            if ($currentPassword === '' || !$current['password_hash']
                || !password_verify($currentPassword, $current['password_hash'])) {
                json_error('Your current password is incorrect', 403);
            }
        }

        if ($wantsEmail) {
            $email = strtolower((string)(self::clean($b['email']) ?? ''));
            if (!$email || !filter_var($email, FILTER_VALIDATE_EMAIL)) json_error('A valid email is required', 400);
            if (Profile::emailTaken($email, $id)) json_error('That email is already registered', 409);
            $data['email'] = $email;
        }
        if ($wantsPassword) {
            if (strlen((string)$b['new_password']) < 6) json_error('New password must be at least 6 characters', 400);
            $data['password_hash'] = password_hash((string)$b['new_password'], PASSWORD_BCRYPT);
        }

        if (!$data) {
            // A request carrying only Aadhaar or PAN from a linked customer
            // arrives here with everything stripped out, and "Nothing to
            // update" is a confusing thing to be told when you just typed
            // something. Say what actually happened.
            $refused = $linkedCustomerId
                && (array_key_exists('aadhaar', $b) || array_key_exists('pan', $b));
            json_error(
                $refused
                    ? 'Aadhaar and PAN are held on your file by RR Groups. Ask your agent or the office to change them.'
                    : 'Nothing to update',
                $refused ? 403 : 400
            );
        }

        $rows = Profile::updateWhere($data, ' WHERE id = ?', [$id]);
        json_out(['profile' => self::withCustomerDetails($rows[0] ?? null)]);
    }

    private function login(): void
    {
        if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
            json_error('Method not allowed', 405);
        }
        $body = $this->body();
        $input = trim((string)($body['identifier'] ?? $body['email'] ?? $body['mobile'] ?? ''));
        $password = (string)($body['password'] ?? '');
        if ($input === '' || $password === '') {
            json_error('Mobile number or Email ID and PIN/Password are required', 400);
        }

        $user = Profile::findByIdentifier($input);
        if (!$user || !$user['password_hash'] || !password_verify($password, $user['password_hash'])) {
            json_error('Invalid mobile number / email or PIN', 401);
        }
        if ($user['status'] === 'inactive') {
            json_error('Your account is inactive. Please contact the administrator.', 403);
        }
        $this->assertNotSoftDeleted($user);

        $token = Jwt::encode([
            'sub'   => $user['id'],
            'email' => $user['email'],
            'role'  => $user['role'],
        ]);
        unset($user['password_hash']);
        json_out([
            'token'   => $token,
            'user'    => ['id' => $user['id'], 'email' => $user['email']],
            // Overlaid here too, not only in `me`. Sign-in is what paints the
            // sidebar first, and a customer whose avatar only arrives with the
            // following `me` sees her initials flash up and then change.
            'profile' => self::withCustomerDetails($user),
        ]);
    }

    /**
     * Refuse a login for a soft-deleted account.
     *
     * Two separate rows can be flagged, and both have to be checked:
     *
     *  - the profile itself (delflag = 1), i.e. the login was deleted; and
     *  - for a customer login, the linked `customers` row. Deleting a customer
     *    does not touch their profile, so without this a deleted customer
     *    would keep signing in and seeing a portal built from a record that no
     *    longer appears anywhere else in the app.
     */
    private function assertNotSoftDeleted(array $user): void
    {
        if ((int)($user['delflag'] ?? 0) === 1) {
            json_error(
                'This login has been deleted. Please contact the administrator to create a new account.',
                403
            );
        }

        $role = strtolower(trim((string)($user['role'] ?? '')));
        if ($role !== 'customer' || empty($user['customer_id'])) {
            return;
        }

        $customer = Customer::firstRaw(' WHERE id = ?', [$user['customer_id']]);

        // No linked record at all is the same situation as a deleted one:
        // there is nothing for the portal to show.
        if (!$customer || (int)($customer['delflag'] ?? 0) === 1) {
            json_error(
                'This customer record has been deleted and is no longer active. '
                . 'Please contact the office to create a new customer.',
                403
            );
        }
    }

    /** Find the account for a reset request, verifying email or mobile. */
    private function findResetUser(array $b): array
    {
        $input  = trim((string)($b['identifier'] ?? $b['email'] ?? ''));
        $mobile = preg_replace('/\D+/', '', (string)($b['mobile'] ?? '')); // digits only
        if ($input === '' && $mobile === '') {
            json_error('Mobile number or Email ID is required', 400);
        }
        $user = null;
        if ($input !== '') {
            $user = Profile::findByIdentifier($input);
        }
        if (!$user && $mobile !== '') {
            $user = Profile::findByIdentifier($mobile);
        }
        if (!$user) {
            json_error('No account matches that mobile number or email ID', 404);
        }
        if (($user['status'] ?? '') === 'inactive') {
            json_error('Your account is inactive. Please contact the administrator.', 403);
        }
        return $user;
    }

    /**
     * Step 1 of reset: verify email + mobile, generate a 6-digit OTP, store it
     * (hashed, 5-minute expiry) and "send" it. No SMTP/SMS provider is wired,
     * so the code is returned in `demo_otp` for on-screen display; in production
     * that field would be removed and the code delivered by SMS/email instead.
     */
    private function requestOtp(): void
    {
        if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
            json_error('Method not allowed', 405);
        }
        $user = $this->findResetUser($this->body());

        $otp = str_pad((string)random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        Profile::updateWhere(
            [
                'reset_otp_hash'    => password_hash($otp, PASSWORD_BCRYPT),
                'reset_otp_expires' => date('Y-m-d H:i:s', time() + 300),
            ],
            ' WHERE id = ?',
            [$user['id']],
        );

        // Deliver the OTP over any configured channel (email / SMS).
        $emailConfigured = Mailer::configured();
        $smsConfigured   = Sms::configured();
        $demo            = !$emailConfigured && !$smsConfigured;

        $name = $user['full_name'] ?: 'there';
        $subject = 'Your RR Groups password reset code';
        $body = "Hi $name,\n\n"
              . "Your RR Groups password reset OTP is: $otp\n\n"
              . "This code expires in 5 minutes. If you didn't request this, you can ignore this message.\n\n"
              . "— RR Groups";
        $html = self::otpEmailHtml($name, $otp);

        $emailSent = $emailConfigured && !empty($user['email']) ? Mailer::send($user['email'], $subject, $body, $html) : false;
        $smsSent   = $smsConfigured   && !empty($user['mobile']) ? Sms::sendOtp((string)$user['mobile'], $otp) : false;

        if (!$demo && !$emailSent && !$smsSent) {
            json_error('We could not send the OTP right now. Please try again shortly.', 502);
        }

        $mobile = (string)($user['mobile'] ?? '');
        $channels = [];
        if ($emailSent) $channels[] = 'email';
        if ($smsSent)   $channels[] = 'sms';

        $resp = [
            'ok'           => true,
            'channels'     => $channels,
            'sent_to'      => self::maskMobile($mobile),
            'email_masked' => self::maskEmail((string)($user['email'] ?? '')),
        ];
        if ($demo) {
            $resp['demo_otp'] = $otp; // DEMO ONLY — shown when no email/SMS provider is configured.
        }
        json_out($resp);
    }

    private static function maskMobile(string $m): string
    {
        $m = preg_replace('/\D+/', '', $m);
        return strlen($m) >= 4 ? str_repeat('•', max(0, strlen($m) - 4)) . substr($m, -4) : $m;
    }

    private static function maskEmail(string $e): string
    {
        if (!str_contains($e, '@')) return $e;
        [$u, $d] = explode('@', $e, 2);
        $head = substr($u, 0, 1);
        return $head . str_repeat('•', max(1, strlen($u) - 1)) . '@' . $d;
    }

    /** Branded HTML for the OTP email (table-based, inline styles for email clients). */
    private static function otpEmailHtml(string $name, string $otp): string
    {
        $name = htmlspecialchars($name, ENT_QUOTES, 'UTF-8');
        $otp  = htmlspecialchars($otp, ENT_QUOTES, 'UTF-8');
        $year = date('Y');
        return <<<HTML
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background:#f4f6fb;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f6fb;padding:32px 12px;font-family:Arial,Helvetica,sans-serif;">
    <tr><td align="center">
      <table role="presentation" width="480" cellpadding="0" cellspacing="0" style="width:480px;max-width:480px;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #eef0f6;">
        <!-- header -->
        <tr><td style="background:#0d1226;padding:26px 32px;">
          <table role="presentation" cellpadding="0" cellspacing="0"><tr>
            <td style="width:42px;height:42px;background:#a87615;border-radius:21px;color:#2e1f04;font-size:15px;font-weight:bold;text-align:center;line-height:42px;">RR</td>
            <td style="padding-left:12px;color:#ffffff;font-size:18px;font-weight:bold;letter-spacing:-0.3px;">RR Groups</td>
          </tr></table>
        </td></tr>
        <!-- body -->
        <tr><td style="padding:32px 32px 8px;">
          <p style="margin:0 0 6px;color:#0d1226;font-size:19px;font-weight:bold;">Password reset code</p>
          <p style="margin:0 0 22px;color:#5f6890;font-size:14px;line-height:1.55;">Hi $name, use the one-time code below to reset your RR Groups password.</p>
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
            <td align="center" style="background:#fdf8ec;border:1px solid #f3da88;border-radius:12px;padding:20px;">
              <div style="font-size:36px;font-weight:bold;letter-spacing:12px;color:#8a5f13;font-family:'Courier New',Courier,monospace;">$otp</div>
            </td>
          </tr></table>
          <p style="margin:20px 0 0;color:#5f6890;font-size:13px;line-height:1.55;">This code expires in <b style="color:#0d1226;">5 minutes</b>. If you didn't request a password reset, you can safely ignore this email — your password won't change.</p>
        </td></tr>
        <!-- footer -->
        <tr><td style="padding:22px 32px 26px;">
          <hr style="border:none;border-top:1px solid #eef0f6;margin:0 0 16px;">
          <p style="margin:0;color:#8891b3;font-size:12px;line-height:1.5;">RR Groups &middot; Loan &amp; Collection Suite<br>&copy; $year RR Groups. This is an automated security message.</p>
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>
HTML;
    }

    /**
     * Last step of reset: set the new password. Needs proof the OTP was
     * verified — the `reset_token` from verify_otp, or (for app builds older
     * than the separate OTP screen) the OTP itself.
     */
    private function resetPassword(): void
    {
        if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
            json_error('Method not allowed', 405);
        }
        $b = $this->body();
        $user = $this->findResetUser($b);

        $token = trim((string)($b['reset_token'] ?? ''));
        $otp = preg_replace('/\D+/', '', (string)($b['otp'] ?? ''));
        $new = (string)($b['new_password'] ?? '');
        if ($token === '' && $otp === '') {
            json_error('Please verify the OTP before setting a new password', 400);
        }
        if (strlen($new) < 6) {
            json_error('New password must be at least 6 characters', 400);
        }
        if (strlen($new) > 64) {
            json_error('New password must be at most 64 characters', 400);
        }
        // Older app builds don't send confirm_password; only check it when sent.
        if (array_key_exists('confirm_password', $b)
            && (string)$b['confirm_password'] !== $new) {
            json_error('Passwords do not match', 400);
        }

        if ($token !== '') {
            if (!self::resetTokenValid($token, $user)) {
                json_error('Your OTP verification has expired. Please verify the OTP again.', 400);
            }
        } else {
            $hash    = (string)($user['reset_otp_hash'] ?? '');
            $expires = (string)($user['reset_otp_expires'] ?? '');
            if ($hash === '' || $expires === '') {
                json_error('Please request an OTP first', 400);
            }
            if (strtotime($expires) < time()) {
                json_error('That OTP has expired. Please request a new one.', 400);
            }
            if (!password_verify($otp, $hash)) {
                json_error('Incorrect OTP. Please check and try again.', 400);
            }
        }

        Profile::updateWhere(
            [
                'password_hash'     => password_hash($new, PASSWORD_BCRYPT),
                'reset_otp_hash'    => null,
                'reset_otp_expires' => null,
            ],
            ' WHERE id = ?',
            [$user['id']],
        );
        json_out(['ok' => true]);
    }

    /**
     * Check email + mobile + OTP, so the app only opens its new-password
     * screen for the right code. Returns a `reset_token` the app sends back
     * with reset_password as proof of this check.
     */
    private function verifyOtp(): void
    {
        if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
            json_error('Method not allowed', 405);
        }
        $b = $this->body();
        $user = $this->findResetUser($b);

        $otp = preg_replace('/\D+/', '', (string)($b['otp'] ?? ''));
        if ($otp === '') {
            json_error('Enter the OTP sent to your email', 400);
        }

        $hash    = (string)($user['reset_otp_hash'] ?? '');
        $expires = (string)($user['reset_otp_expires'] ?? '');
        if ($hash === '' || $expires === '') {
            json_error('Please request an OTP first', 400);
        }
        if (strtotime($expires) < time()) {
            json_error('That OTP has expired. Please request a new one.', 400);
        }
        if (!password_verify($otp, $hash)) {
            json_error('Incorrect OTP. Please check and try again.', 400);
        }

        json_out(['ok' => true, 'reset_token' => self::issueResetToken($user)]);
    }

    /** How long a verified OTP may be used to set a new password. */
    private const RESET_TOKEN_TTL = 600;

    /**
     * Proof that this user just verified their OTP, handed to the app by
     * verify_otp and sent back with reset_password. Stateless — no session or
     * cookie, which the app does not keep — and deliberately not a JWT: it is
     * signed with a different key and has two parts, so it can never pass
     * `Jwt::decode()` and be used as a login token.
     *
     * It is tied to the OTP that was verified, so it stops working once that
     * code is used (the hash is cleared) or replaced by a new one.
     */
    private static function issueResetToken(array $user): string
    {
        $payload = self::b64url(json_encode([
            'sub' => (string)$user['id'],
            'otp' => self::otpFingerprint($user),
            'exp' => time() + self::RESET_TOKEN_TTL,
        ]));
        return $payload . '.' . self::b64url(self::resetSignature($payload));
    }

    private static function resetTokenValid(string $token, array $user): bool
    {
        $parts = explode('.', $token);
        if (count($parts) !== 2) {
            return false;
        }
        [$payload, $sig] = $parts;
        if (!hash_equals(self::b64url(self::resetSignature($payload)), $sig)) {
            return false;
        }
        $claims = json_decode((string)base64_decode(strtr($payload, '-_', '+/')), true);
        return is_array($claims)
            && (string)($claims['sub'] ?? '') === (string)$user['id']
            && (int)($claims['exp'] ?? 0) >= time()
            && !empty($user['reset_otp_hash'])
            && hash_equals(self::otpFingerprint($user), (string)($claims['otp'] ?? ''));
    }

    private static function otpFingerprint(array $user): string
    {
        return substr(hash('sha256', (string)($user['reset_otp_hash'] ?? '')), 0, 32);
    }

    private static function resetSignature(string $payload): string
    {
        return hash_hmac('sha256', $payload, config('jwt_secret') . '|password-reset', true);
    }

    private static function b64url(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }

    private function me(): void
    {
        $claims = $this->requireAuth();
        $user = Profile::findPublic($claims['sub']);
        if (!$user) {
            json_error('User not found', 404);
        }
        json_out([
            'user'    => ['id' => $user['id'], 'email' => $user['email']],
            'profile' => self::withCustomerDetails($user),
        ]);
    }

    /**
     * Fill a customer's profile with the details their customer record holds.
     *
     * `profiles` and `customers` both have address, occupation, aadhaar and
     * pan. For somebody who is a customer, only the second is filled in — by
     * the admin, from documents on file — and the first was a second copy
     * that nothing ever wrote. My Profile read the empty one, so a customer
     * saw four blank boxes beside an admin screen showing all four in full.
     *
     * The customer record wins where it has something. A value sitting on the
     * profile is not thrown away: for an admin or an agent it is the only
     * copy there is, and for a customer it is what fills the gap when the
     * office has not recorded that field yet.
     */
    private static function withCustomerDetails(?array $profile): ?array
    {
        if (!$profile) return null;
        if (($profile['role'] ?? '') !== 'customer') return $profile;
        $customerId = $profile['customer_id'] ?? null;
        if (!$customerId) return $profile;

        // Everything below is an enhancement, and this method runs inside
        // `me` — the first call every page load makes. A profile without the
        // overlay is a profile with four empty fields; a profile that throws
        // is an app that will not start. So the whole of it fails quietly and
        // hands back what it was given.
        try {
            // Named columns, not `*`. This runs inside `me`, the first call
            // every page load makes, and the four scanned KYC images come to
            // about half a megabyte — which was being sent on every navigation
            // for the benefit of no screen at all. Nothing read them.
            $customer = Customer::select(
                ' WHERE id = ?', [$customerId], '', ' LIMIT 1',
                '`id`, `address`, `occupation`, `aadhaar`, `pan`, `photo_url`,'
                . " (`aadhaar_front_url` IS NOT NULL AND `aadhaar_front_url` <> '') AS `has_aadhaar_front`,"
                . " (`aadhaar_back_url`  IS NOT NULL AND `aadhaar_back_url`  <> '') AS `has_aadhaar_back`,"
                . " (`pan_url`           IS NOT NULL AND `pan_url`           <> '') AS `has_pan_doc`,"
                . " (`signature_url`     IS NOT NULL AND `signature_url`     <> '') AS `has_signature`"
            )[0] ?? null;
            if (!$customer) return $profile;

            foreach (['address', 'occupation', 'aadhaar', 'pan'] as $f) {
                $fromCustomer = $customer[$f] ?? null;
                if ($fromCustomer !== null && $fromCustomer !== '') $profile[$f] = $fromCustomer;
            }

            // Which papers the office holds, as four bytes rather than four
            // images. The pictures themselves come from `photo.php`, which
            // already lets a customer fetch her own.
            foreach (['has_aadhaar_front', 'has_aadhaar_back', 'has_pan_doc', 'has_signature'] as $f) {
                $profile[$f] = !empty($customer[$f]);
            }

            /**
             * Her photograph, as her avatar.
             *
             * The admin's customer list draws `customers.photo_url`; her own
             * sidebar draws `profiles.avatar_url`. Nothing kept the second in
             * step until photos started being mirrored on save, so everybody
             * photographed before that has a picture at the office and
             * initials at her own login — which is exactly what was reported.
             *
             * Two things happen here. The profile being returned gets the
             * photo straight away, so her sidebar is right on this very page
             * load; and the blank column is filled in, so every other screen
             * that reads `profiles` catches up too and this stops being a
             * question that can be asked again.
             */
            $photo = (string)($customer['photo_url'] ?? '');
            if ($photo !== '' && (string)($profile['avatar_url'] ?? '') === '') {
                $profile['avatar_url'] = $photo;
                try {
                    Database::pdo()
                        ->prepare("UPDATE `profiles` SET `avatar_url` = ?
                                    WHERE `id` = ? AND (`avatar_url` IS NULL OR `avatar_url` = '')")
                        ->execute([$photo, $profile['id'] ?? '']);
                } catch (\Throwable $e) {
                    // Showing her the photo matters; writing it back is a
                    // tidy-up, and a failed tidy-up must not fail the page.
                    error_log('avatar backfill failed for ' . ($profile['id'] ?? '?') . ': ' . $e->getMessage());
                }
            }
        } catch (\Throwable $e) {
            error_log('withCustomerDetails failed for profile ' . ($profile['id'] ?? '?') . ': ' . $e->getMessage());
        }
        return $profile;
    }}
