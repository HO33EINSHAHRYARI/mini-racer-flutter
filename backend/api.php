<?php
declare(strict_types=1);

if (extension_loaded('zlib') && !headers_sent() && !ini_get('zlib.output_compression')) {
    @ob_start('ob_gzhandler');
}

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store, no-cache, must-revalidate, max-age=0');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

$dataDir = __DIR__ . '/data';
if (!is_dir($dataDir)) {
    @mkdir($dataDir, 0755, true);
}
$htFile = $dataDir . '/.htaccess';
if (!file_exists($htFile)) {
    @file_put_contents($htFile, "Deny from all\n");
}

function mr_json_out(array $payload, int $code = 200): void {
    http_response_code($code);
    echo json_encode($payload, JSON_UNESCAPED_UNICODE);
    exit;
}

function mr_clean_track(string $track): string {
    $clean = preg_replace('/[^a-zA-Z0-9_\-]/', '', $track);
    if ($clean !== '') return $clean;
    $tz = new DateTimeZone('Asia/Tehran');
    return 'daily_' . (new DateTimeImmutable('now', $tz))->format('Y-m-d');
}

function mr_load_json(string $file): array {
    if (!file_exists($file)) return [];
    $fp = @fopen($file, 'r');
    if (!$fp) return [];
    flock($fp, LOCK_SH);
    $raw = stream_get_contents($fp);
    flock($fp, LOCK_UN);
    fclose($fp);
    $decoded = $raw ? json_decode($raw, true) : null;
    return is_array($decoded) ? $decoded : [];
}

function mr_with_locked_json(string $file, callable $fn) {
    $fp = fopen($file, 'c+');
    if (!$fp) {
        mr_json_out(['ok' => false, 'message' => 'خطا در دسترسی به حافظه سرور'], 500);
    }
    flock($fp, LOCK_EX);
    $contents = stream_get_contents($fp);
    $data = $contents ? json_decode($contents, true) : [];
    if (!is_array($data)) $data = [];

    $result = $fn($data);

    ftruncate($fp, 0);
    rewind($fp);
    fwrite($fp, json_encode($data, JSON_UNESCAPED_UNICODE));
    fflush($fp);
    flock($fp, LOCK_UN);
    fclose($fp);
    return $result;
}

function mr_user_payload(array $u): array {
    $medals = is_array($u['medals'] ?? null) ? $u['medals'] : [];
    $bestTimes = is_array($u['best_times'] ?? null) ? $u['best_times'] : [];
    return [
        'email' => $u['email'] ?? '',
        'username' => $u['username'] ?? 'راننده',
        'avatar_id' => $u['avatar_id'] ?? 'helmet',
        'avatar_photo' => $u['avatar_photo'] ?? null,
        'selected_car' => $u['selected_car'] ?? 'f1_crimson',
        'selected_trail' => $u['selected_trail'] ?? 'smoke',
        'medals' => empty($medals) ? new stdClass() : $medals,
        'best_times' => empty($bestTimes) ? new stdClass() : $bestTimes,
        'is_premium' => !empty($u['is_premium']),
        'is_admin' => !empty($u['is_admin']),
        'token' => $u['token'] ?? '',
    ];
}

function mr_merge_aliases_in_rows(array &$rows, array $aliases, string $targetPlayer, ?string $avatarId, ?string $userEmail = null): void {
    $aliasLower = [];
    foreach (array_slice($aliases, 0, 8) as $a) {
        $s = mb_strtolower(mb_substr(trim((string)$a), 0, 24));
        if ($s !== '') $aliasLower[$s] = true;
    }
    $targetLower = mb_strtolower(trim($targetPlayer));
    $aliasLower[$targetLower] = true;
    $emailLower = $userEmail ? mb_strtolower(trim($userEmail)) : null;

    $bestRow = null;
    $kept = [];
    foreach ($rows as $r) {
        $pLower = mb_strtolower(trim((string)($r['player'] ?? '')));
        $rEmail = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
        $matchesEmail = $emailLower !== null && $rEmail !== null && $rEmail === $emailLower;
        $matchesName = isset($aliasLower[$pLower]) && ($rEmail === null || $emailLower === null || $rEmail === $emailLower);
        if ($matchesEmail || $matchesName) {
            if ($bestRow === null || ((int)($r['time_ms'] ?? PHP_INT_MAX)) < ((int)($bestRow['time_ms'] ?? PHP_INT_MAX))) {
                $bestRow = $r;
            }
        } else {
            $kept[] = $r;
        }
    }

    if ($bestRow !== null) {
        $bestRow['player'] = $targetPlayer;
        if ($avatarId) $bestRow['avatar_id'] = $avatarId;
        if ($emailLower) $bestRow['user_email'] = $emailLower;
        $kept[] = $bestRow;
        usort($kept, function ($a, $b) {
            return ((int)($a['time_ms'] ?? 0)) <=> ((int)($b['time_ms'] ?? 0));
        });
        $rows = array_slice($kept, 0, 50);
    }
}

function mr_merge_aliases_across_leaderboards(string $dataDir, array $aliases, string $targetPlayer, ?string $avatarId, ?string $userEmail = null): array {
    $bestTimes = [];
    $files = glob($dataDir . '/lb_*.json') ?: [];
    $targetLower = mb_strtolower(trim($targetPlayer));
    $emailLower = $userEmail ? mb_strtolower(trim($userEmail)) : null;
    foreach ($files as $file) {
        $trackId = preg_replace('/^lb_(.+)\.json$/', '$1', basename($file));
        $t = mr_with_locked_json($file, function (&$rows) use ($aliases, $targetPlayer, $avatarId, $targetLower, $emailLower) {
            mr_merge_aliases_in_rows($rows, $aliases, $targetPlayer, $avatarId, $emailLower);
            foreach ($rows as $r) {
                $rEmail = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
                $pLower = mb_strtolower(trim((string)($r['player'] ?? '')));
                if (($emailLower !== null && $rEmail === $emailLower) || $pLower === $targetLower) {
                    return (int)($r['time_ms'] ?? 0);
                }
            }
            return null;
        });
        if ($t !== null && $t > 0) {
            $bestTimes[$trackId] = $t;
        }
    }
    return $bestTimes;
}

$usersFile = $dataDir . '/users.json';
$action = $_GET['action'] ?? ($_POST['action'] ?? 'get_leaderboard');
$rawInput = file_get_contents('php://input');
$body = $rawInput ? (json_decode($rawInput, true) ?: []) : [];

if ($action === 'register') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $password = (string)($body['password'] ?? '');
    $username = trim((string)($body['username'] ?? ''));
    $avatarId = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['avatar_id'] ?? 'helmet')) ?: 'helmet';
    $car = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['selected_car'] ?? 'f1_crimson')) ?: 'f1_crimson';
    $trail = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['selected_trail'] ?? 'smoke')) ?: 'smoke';

    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
        mr_json_out(['ok' => false, 'message' => 'ایمیل وارد شده معتبر نیست.'], 400);
    }
    if (mb_strlen($password, 'UTF-8') < 6) {
        mr_json_out(['ok' => false, 'message' => 'رمز عبور باید حداقل ۶ کاراکتر باشد.'], 400);
    }
    if (!preg_match('/^[a-zA-Z0-9]{3,16}$/', $username)) {
        mr_json_out(['ok' => false, 'message' => 'نام کاربری باید ۳ تا ۱۶ کاراکتر انگلیسی یا عدد باشد.'], 400);
    }
    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];

    $res = mr_with_locked_json($usersFile, function (&$users) use ($email, $password, $username, $avatarId, $car, $trail, $dataDir, $aliases) {
        if (isset($users[$email])) {
            return ['ok' => false, 'code' => 409, 'message' => 'این ایمیل قبلاً ثبت‌نام شده است.'];
        }
        $unameLower = mb_strtolower($username);
        foreach ($users as $existing) {
            if (mb_strtolower(trim((string)($existing['username'] ?? ''))) === $unameLower) {
                return ['ok' => false, 'code' => 409, 'message' => 'این نام کاربری قبلاً انتخاب شده است. نام دیگری وارد کنید.'];
            }
        }

        $mergedTimes = mr_merge_aliases_across_leaderboards($dataDir, $aliases, $username, $avatarId, $email);
        $token = bin2hex(random_bytes(24));
        $users[$email] = [
            'email' => $email,
            'password_hash' => password_hash($password, PASSWORD_DEFAULT),
            'username' => $username,
            'avatar_id' => $avatarId,
            'avatar_photo' => null,
            'selected_car' => $car,
            'selected_trail' => $trail,
            'medals' => [],
            'best_times' => $mergedTimes,
            'token' => $token,
            'reset_code' => null,
            'reset_expires' => 0,
            'created_at' => time(),
        ];
        return ['ok' => true, 'user' => mr_user_payload($users[$email])];
    });

    if (!$res['ok']) {
        mr_json_out(['ok' => false, 'message' => $res['message']], $res['code'] ?? 400);
    }
    mr_json_out(['ok' => true, 'message' => 'ثبت‌نام با موفقیت انجام شد.', 'user' => $res['user']]);
}

if ($action === 'login') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $password = (string)($body['password'] ?? '');
    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];

    $res = mr_with_locked_json($usersFile, function (&$users) use ($email, $password, $dataDir, $aliases) {
        if (!isset($users[$email]) || !password_verify($password, (string)($users[$email]['password_hash'] ?? ''))) {
            return ['ok' => false, 'code' => 401, 'message' => 'ایمیل یا رمز عبور اشتباه است.'];
        }
        $users[$email]['token'] = bin2hex(random_bytes(24));
        $uname = (string)($users[$email]['username'] ?? 'راننده');
        $avId = (string)($users[$email]['avatar_id'] ?? 'helmet');
        $merged = mr_merge_aliases_across_leaderboards($dataDir, $aliases, $uname, $avId, $email);
        if (!is_array($users[$email]['best_times'] ?? null)) $users[$email]['best_times'] = [];
        foreach ($merged as $tid => $ms) {
            if (!isset($users[$email]['best_times'][$tid]) || $ms < (int)$users[$email]['best_times'][$tid]) {
                $users[$email]['best_times'][$tid] = $ms;
            }
        }
        return ['ok' => true, 'user' => mr_user_payload($users[$email])];
    });

    if (!$res['ok']) {
        mr_json_out(['ok' => false, 'message' => $res['message']], $res['code'] ?? 401);
    }
    mr_json_out(['ok' => true, 'message' => 'خوش آمدید!', 'user' => $res['user']]);
}

if ($action === 'forgot_password') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $res = mr_with_locked_json($usersFile, function (&$users) use ($email) {
        if (!isset($users[$email])) {
            return ['ok' => false, 'code' => 404, 'message' => 'کاربری با این ایمیل پیدا نشد.'];
        }
        $code = (string)random_int(100000, 999999);
        $users[$email]['reset_code'] = $code;
        $users[$email]['reset_expires'] = time() + 900;
        return ['ok' => true, 'code' => $code, 'username' => $users[$email]['username'] ?? 'راننده'];
    });

    if (!$res['ok']) {
        mr_json_out(['ok' => false, 'message' => $res['message']], $res['code'] ?? 404);
    }

    $subject = 'کد بازیابی رمز عبور Mini Racer';
    $msg = "سلام {$res['username']}،\n\nکد بازیابی رمز عبور شما در Mini Racer:\n{$res['code']}\n\nاین کد تا ۱۵ دقیقه معتبر است.";
    $headers = "From: noreply@arefazad.ir\r\nContent-Type: text/plain; charset=UTF-8\r\n";
    $sent = @mail($email, $subject, $msg, $headers);
    if (!$sent) {
        mr_json_out(['ok' => false, 'message' => 'ارسال ایمیل با خطا مواجه شد. لطفاً لحظاتی دیگر تلاش کنید.'], 500);
    }

    mr_json_out(['ok' => true, 'message' => 'کد ۶ رقمی بازیابی به ایمیل شما ارسال شد.']);
}

if ($action === 'reset_password') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $code = trim((string)($body['code'] ?? ''));
    $newPass = (string)($body['new_password'] ?? '');

    if (mb_strlen($newPass, 'UTF-8') < 6) {
        mr_json_out(['ok' => false, 'message' => 'رمز عبور جدید باید حداقل ۶ کاراکتر باشد.'], 400);
    }

    $res = mr_with_locked_json($usersFile, function (&$users) use ($email, $code, $newPass) {
        if (!isset($users[$email])) {
            return ['ok' => false, 'message' => 'کاربر یافت نشد.'];
        }
        $u = &$users[$email];
        if ((string)($u['reset_code'] ?? '') !== $code || (int)($u['reset_expires'] ?? 0) < time()) {
            return ['ok' => false, 'message' => 'کد بازیابی نامعتبر یا منقضی شده است.'];
        }
        $u['password_hash'] = password_hash($newPass, PASSWORD_DEFAULT);
        $u['reset_code'] = null;
        $u['reset_expires'] = 0;
        return ['ok' => true];
    });

    if (!$res['ok']) {
        mr_json_out(['ok' => false, 'message' => $res['message']], 400);
    }
    mr_json_out(['ok' => true, 'message' => 'رمز عبور با موفقیت تغییر یافت. اکنون وارد شوید.']);
}

if ($action === 'update_profile') {
    $token = trim((string)($body['token'] ?? ''));
    if ($token === '') {
        mr_json_out(['ok' => false, 'message' => 'توکن نامعتبر است.'], 401);
    }

    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];
    $res = mr_with_locked_json($usersFile, function (&$users) use ($token, $body, $dataDir, $aliases) {
        foreach ($users as $uEmail => &$u) {
            if (($u['token'] ?? '') === $token) {
                $oldName = (string)($u['username'] ?? '');
                if (!empty($body['username'])) {
                    $newName = trim((string)$body['username']);
                    if (!preg_match('/^[a-zA-Z0-9]{3,16}$/', $newName)) {
                        return ['ok' => false, 'code' => 400, 'message' => 'نام کاربری باید ۳ تا ۱۶ کاراکتر انگلیسی یا عدد باشد.'];
                    }
                    $newLower = mb_strtolower($newName);
                    foreach ($users as $otherEmail => $other) {
                        if ($otherEmail !== $uEmail && mb_strtolower(trim((string)($other['username'] ?? ''))) === $newLower) {
                            return ['ok' => false, 'code' => 409, 'message' => 'این نام کاربری قبلاً انتخاب شده است.'];
                        }
                    }
                    $u['username'] = $newName;
                }
                if (!empty($body['avatar_id'])) {
                    $u['avatar_id'] = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['avatar_id']) ?: 'helmet';
                }
                if (array_key_exists('avatar_photo', $body)) {
                    $photo = $body['avatar_photo'];
                    $validPhoto = null;
                    if (is_string($photo) && $photo !== '' && strlen($photo) <= 120000) {
                        $rawImg = base64_decode($photo, true);
                        if ($rawImg !== false && strlen($rawImg) >= 12) {
                            $isPng = substr($rawImg, 0, 4) === "\x89PNG";
                            $isJpg = substr($rawImg, 0, 3) === "\xFF\xD8\xFF";
                            $isWebp = substr($rawImg, 0, 4) === "RIFF" && substr($rawImg, 8, 4) === "WEBP";
                            if ($isPng || $isJpg || $isWebp) {
                                $validPhoto = $photo;
                            }
                        }
                    }
                    $u['avatar_photo'] = $validPhoto;
                }
                if (!empty($body['selected_car'])) {
                    $u['selected_car'] = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['selected_car']) ?: 'f1_crimson';
                }
                if (!empty($body['selected_trail'])) {
                    $u['selected_trail'] = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['selected_trail']) ?: 'smoke';
                }
                if (is_array($body['medals'] ?? null)) {
                    $u['medals'] = $body['medals'];
                }
                $allAliases = array_values(array_unique(array_filter(array_merge($aliases, [$oldName]))));
                $merged = mr_merge_aliases_across_leaderboards($dataDir, $allAliases, (string)$u['username'], (string)$u['avatar_id'], (string)$uEmail);
                if (!is_array($u['best_times'] ?? null)) $u['best_times'] = [];
                foreach ($merged as $tid => $ms) {
                    if (!isset($u['best_times'][$tid]) || $ms < (int)$u['best_times'][$tid]) {
                        $u['best_times'][$tid] = $ms;
                    }
                }
                return ['ok' => true, 'user' => mr_user_payload($u)];
            }
        }
        return ['ok' => false, 'code' => 401, 'message' => 'نشست کاربری معتبر نیست.'];
    });

    if (!$res['ok']) {
        mr_json_out(['ok' => false, 'message' => $res['message']], $res['code'] ?? 401);
    }
    mr_json_out(['ok' => true, 'user' => $res['user']]);
}

if ($action === 'get_track_tops') {
    $tracksParam = trim((string)($_GET['tracks'] ?? ''));
    $trackList = $tracksParam !== '' ? array_filter(array_map('mr_clean_track', explode(',', $tracksParam))) : [];
    $meParam = trim((string)($_GET['me'] ?? ''));
    $meKeys = [];
    if ($meParam !== '') {
        foreach (explode(',', $meParam) as $n) {
            $k = mb_strtolower(trim($n));
            if ($k !== '') $meKeys[$k] = true;
        }
    }

    $users = mr_load_json($usersFile);
    $userByName = [];
    $userByEmail = [];
    foreach ($users as $uEmail => $u) {
        $uname = mb_strtolower(trim((string)($u['username'] ?? '')));
        if ($uname !== '') $userByName[$uname] = $u;
        $userByEmail[mb_strtolower((string)$uEmail)] = $u;
    }

    $tops = [];
    foreach (array_slice($trackList, 0, 30) as $track) {
        $file = $dataDir . '/lb_' . $track . '.json';
        $rows = mr_load_json($file);
        if (empty($rows)) continue;

        $first = $rows[0];
        $rEmail = isset($first['user_email']) ? mb_strtolower(trim((string)$first['user_email'])) : null;
        $pKey = mb_strtolower(trim((string)($first['player'] ?? '')));
        $uMatch = ($rEmail && isset($userByEmail[$rEmail])) ? $userByEmail[$rEmail] : ($userByName[$pKey] ?? null);

        $myRank = null;
        $myTimeMs = null;
        if (!empty($meKeys)) {
            foreach ($rows as $idx => $r) {
                $re = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
                $pk = mb_strtolower(trim((string)($r['player'] ?? '')));
                $um = ($re && isset($userByEmail[$re])) ? $userByEmail[$re] : ($userByName[$pk] ?? null);
                $resolvedName = mb_strtolower(trim((string)($um['username'] ?? ($r['player'] ?? ''))));
                if (isset($meKeys[$pk]) || ($resolvedName !== '' && isset($meKeys[$resolvedName]))) {
                    $myRank = $idx + 1;
                    $myTimeMs = (int)($r['time_ms'] ?? 0);
                    break;
                }
            }
        }

        $tops[$track] = [
            'top' => [
                'player' => $uMatch['username'] ?? ($first['player'] ?? 'راننده'),
                'time_ms' => (int)($first['time_ms'] ?? 0),
                'car' => $first['car'] ?? 'f1_crimson',
                'avatar_id' => $uMatch['avatar_id'] ?? ($first['avatar_id'] ?? null),
                'avatar_photo' => $uMatch['avatar_photo'] ?? null,
                'updated_at' => (int)($first['updated_at'] ?? 0),
            ],
            'my_rank' => $myRank,
            'my_time_ms' => $myTimeMs,
        ];
    }

    mr_json_out([
        'ok' => true,
        'tops' => $tops,
    ]);
}

if ($action === 'get_leaderboard') {
    $track = mr_clean_track((string)($_GET['track'] ?? ''));
    $file = $dataDir . '/lb_' . $track . '.json';
    $rows = mr_load_json($file);
    $users = mr_load_json($usersFile);
    $userByName = [];
    $userByEmail = [];
    foreach ($users as $uEmail => $u) {
        $uname = mb_strtolower(trim((string)($u['username'] ?? '')));
        if ($uname !== '') $userByName[$uname] = $u;
        $userByEmail[mb_strtolower((string)$uEmail)] = $u;
    }

    $publicRows = [];
    foreach (array_slice($rows, 0, 50) as $r) {
        $rEmail = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
        $pKey = mb_strtolower(trim((string)($r['player'] ?? '')));
        $uMatch = ($rEmail && isset($userByEmail[$rEmail])) ? $userByEmail[$rEmail] : ($userByName[$pKey] ?? null);
        $publicRows[] = [
            'player' => $uMatch['username'] ?? ($r['player'] ?? 'راننده'),
            'time_ms' => (int)($r['time_ms'] ?? 0),
            'car' => $r['car'] ?? 'f1_crimson',
            'avatar_id' => $uMatch['avatar_id'] ?? ($r['avatar_id'] ?? null),
            'avatar_photo' => $uMatch['avatar_photo'] ?? null,
            'updated_at' => (int)($r['updated_at'] ?? 0),
        ];
    }

    $topGhost = null;
    if (!empty($rows[0]['ghost']) && is_array($rows[0]['ghost'])) {
        $topEmail = isset($rows[0]['user_email']) ? mb_strtolower(trim((string)$rows[0]['user_email'])) : null;
        $topKey = mb_strtolower(trim((string)($rows[0]['player'] ?? '')));
        $topUser = ($topEmail && isset($userByEmail[$topEmail])) ? $userByEmail[$topEmail] : ($userByName[$topKey] ?? null);
        $topGhost = [
            'player' => $topUser['username'] ?? ($rows[0]['player'] ?? 'قهرمان'),
            'time_ms' => (int)($rows[0]['time_ms'] ?? 0),
            'car' => $rows[0]['car'] ?? 'crimson',
            'avatar_id' => $topUser['avatar_id'] ?? ($rows[0]['avatar_id'] ?? null),
            'frames' => $rows[0]['ghost'],
        ];
    }

    mr_json_out([
        'ok' => true,
        'track' => $track,
        'entries' => $publicRows,
        'top_ghost' => $topGhost,
    ]);
}

if ($action === 'report_error') {
    $errFile = $dataDir . '/client_errors.jsonl';
    $entry = json_encode([
        'ts' => time(),
        'app_version' => mb_substr(trim((string)($body['app_version'] ?? '')), 0, 32),
        'platform' => mb_substr(trim((string)($body['platform'] ?? '')), 0, 24),
        'debug' => !empty($body['debug']),
        'player' => mb_substr(trim((string)($body['player'] ?? '')), 0, 32),
        'device_hash' => mb_substr(trim((string)($body['device_hash'] ?? '')), 0, 64),
        'context' => mb_substr(trim((string)($body['context'] ?? '')), 0, 120),
        'error' => mb_substr(trim((string)($body['error'] ?? '')), 0, 500),
        'stack' => mb_substr(trim((string)($body['stack'] ?? '')), 0, 1800),
    ], JSON_UNESCAPED_UNICODE);
    if ($entry !== false) {
        if (file_exists($errFile) && filesize($errFile) > 512 * 1024) {
            @rename($errFile, $errFile . '.old');
        }
        @file_put_contents($errFile, $entry . "\n", FILE_APPEND | LOCK_EX);
    }
    mr_json_out(['ok' => true]);
}

if ($action === 'submit_score') {
    if (!is_array($body) || empty($body)) {
        mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
    }

    $track = mr_clean_track((string)($body['track'] ?? ''));
    $player = trim((string)($body['player'] ?? ''));
    if ($player === '') $player = 'راننده مهمان';
    $player = mb_substr($player, 0, 24);
    $timeMs = (int)($body['time_ms'] ?? 0);
    $car = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['car'] ?? 'f1_crimson')) ?: 'f1_crimson';
    $avatarId = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['avatar_id'] ?? '')) ?: null;
    $token = trim((string)($body['token'] ?? ''));
    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];
    $ghost = $body['ghost'] ?? [];

    if ($timeMs < 3000 || $timeMs > 600000) {
        mr_json_out(['ok' => false, 'error' => 'Invalid race time'], 400);
    }

    $userEmail = null;
    if ($token !== '') {
        $users = mr_load_json($usersFile);
        foreach ($users as $em => $u) {
            if (($u['token'] ?? '') === $token) {
                $userEmail = mb_strtolower((string)$em);
                $player = (string)($u['username'] ?? $player);
                $avatarId = (string)($u['avatar_id'] ?? $avatarId);
                break;
            }
        }
    }

    $cleanGhost = [];
    if (is_array($ghost)) {
        foreach (array_slice($ghost, 0, 1500) as $f) {
            if (is_array($f) && count($f) >= 4) {
                $cleanGhost[] = [
                    round((float)$f[0], 3),
                    round((float)$f[1], 1),
                    round((float)$f[2], 1),
                    round((float)$f[3], 3),
                ];
            }
        }
    }

    $file = $dataDir . '/lb_' . $track . '.json';
    $rankResult = mr_with_locked_json($file, function (&$rows) use ($player, $timeMs, $car, $avatarId, $cleanGhost, $aliases, $userEmail) {
        mr_merge_aliases_in_rows($rows, $aliases, $player, $avatarId, $userEmail);
        $found = false;
        $pLower = mb_strtolower($player);
        foreach ($rows as &$r) {
            $rEmail = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
            $rLower = mb_strtolower((string)($r['player'] ?? ''));
            $isOwnerMatch = ($userEmail !== null && $rEmail === $userEmail);
            $isGuestNameMatch = ($rEmail === null && $rLower === $pLower);
            if ($isOwnerMatch || $isGuestNameMatch) {
                $found = true;
                $r['player'] = $player;
                if ($userEmail) $r['user_email'] = $userEmail;
                if ($avatarId) $r['avatar_id'] = $avatarId;
                if ($timeMs < (int)($r['time_ms'] ?? PHP_INT_MAX)) {
                    $r['time_ms'] = $timeMs;
                    $r['car'] = $car;
                    $r['ghost'] = $cleanGhost;
                    $r['updated_at'] = time();
                }
                break;
            }
        }
        unset($r);

        if (!$found) {
            $rows[] = [
                'player' => $player,
                'user_email' => $userEmail,
                'time_ms' => $timeMs,
                'car' => $car,
                'avatar_id' => $avatarId,
                'ghost' => $cleanGhost,
                'updated_at' => time(),
            ];
        }

        usort($rows, function ($a, $b) {
            $cmp = ((int)($a['time_ms'] ?? 0)) <=> ((int)($b['time_ms'] ?? 0));
            if ($cmp !== 0) return $cmp;
            return ((int)($a['updated_at'] ?? 0)) <=> ((int)($b['updated_at'] ?? 0));
        });
        $rows = array_slice($rows, 0, 50);

        $rank = 1;
        foreach ($rows as $idx => $r) {
            $rEmail = isset($r['user_email']) ? mb_strtolower(trim((string)$r['user_email'])) : null;
            $rLower = mb_strtolower((string)($r['player'] ?? ''));
            $isOwnerMatch = ($userEmail !== null && $rEmail === $userEmail);
            $isGuestNameMatch = ($rEmail === null && $rLower === $pLower);
            if ($isOwnerMatch || $isGuestNameMatch) {
                $rank = $idx + 1;
                break;
            }
        }
        return ['rank' => $rank, 'total' => count($rows)];
    });

    if ($userEmail !== null) {
        mr_with_locked_json($usersFile, function (&$users) use ($userEmail, $track, $timeMs) {
            if (isset($users[$userEmail])) {
                if (!is_array($users[$userEmail]['best_times'] ?? null)) $users[$userEmail]['best_times'] = [];
                $prev = $users[$userEmail]['best_times'][$track] ?? null;
                if ($prev === null || $timeMs < (int)$prev) {
                    $users[$userEmail]['best_times'][$track] = $timeMs;
                }
            }
            return true;
        });
    }

    mr_json_out([
        'ok' => true,
        'rank' => $rankResult['rank'],
        'total' => $rankResult['total'],
    ]);
}

mr_json_out(['ok' => false, 'error' => 'Unsupported action'], 400);
