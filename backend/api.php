<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

// --- Database Configuration (update with your cPanel/DirectAdmin MySQL credentials) ---
$DB_HOST = getenv('MR_DB_HOST') ?: 'localhost';
$DB_NAME = getenv('MR_DB_NAME') ?: 'arefazad_miniracer';
$DB_USER = getenv('MR_DB_USER') ?: 'arefazad_miniracer';
$DB_PASS = getenv('MR_DB_PASS') ?: '';
$MAIL_FROM = getenv('MR_MAIL_FROM') ?: 'noreply@arefazad.ir';

function respond(array $data, int $code = 200): void {
    http_response_code($code);
    echo json_encode($data, JSON_UNESCAPED_UNICODE);
    exit;
}

try {
    $pdo = new PDO(
        "mysql:host={$DB_HOST};dbname={$DB_NAME};charset=utf8mb4",
        $DB_USER,
        $DB_PASS,
        [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        ]
    );
} catch (Throwable $e) {
    respond(['ok' => false, 'message' => 'خطا در اتصال به دیتابیس'], 500);
}

// Auto-bootstrap tables if not created yet
$pdo->exec("
CREATE TABLE IF NOT EXISTS mr_users (
  id INT AUTO_INCREMENT PRIMARY KEY,
  email VARCHAR(190) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  username VARCHAR(64) NOT NULL,
  avatar_id VARCHAR(32) NOT NULL DEFAULT 'helmet',
  selected_car VARCHAR(32) NOT NULL DEFAULT 'crimson',
  selected_trail VARCHAR(32) NOT NULL DEFAULT 'smoke',
  medals_json TEXT NULL,
  auth_token VARCHAR(128) NULL,
  reset_code VARCHAR(12) NULL,
  reset_expires DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_token (auth_token)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
");

$pdo->exec("
CREATE TABLE IF NOT EXISTS mr_records (
  id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NULL,
  track_id VARCHAR(64) NOT NULL,
  player_name VARCHAR(64) NOT NULL,
  avatar_id VARCHAR(32) NOT NULL DEFAULT 'helmet',
  car_id VARCHAR(32) NOT NULL DEFAULT 'crimson',
  time_ms INT NOT NULL,
  ghost_json LONGTEXT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uq_track_player (track_id, player_name),
  INDEX idx_track_time (track_id, time_ms)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
");

$action = $_GET['action'] ?? '';
$rawBody = file_get_contents('php://input');
$body = $rawBody ? (json_decode($rawBody, true) ?: []) : [];

function userPayload(PDO $pdo, array $u): array {
    $stmt = $pdo->prepare('SELECT track_id, time_ms FROM mr_records WHERE user_id = ?');
    $stmt->execute([(int)$u['id']]);
    $bestTimes = [];
    foreach ($stmt->fetchAll() as $row) {
        $bestTimes[$row['track_id']] = (int)$row['time_ms'];
    }
    $medals = $u['medals_json'] ? (json_decode($u['medals_json'], true) ?: []) : [];
    return [
        'id' => (int)$u['id'],
        'email' => $u['email'],
        'username' => $u['username'],
        'avatar_id' => $u['avatar_id'],
        'selected_car' => $u['selected_car'],
        'selected_trail' => $u['selected_trail'],
        'medals' => $medals,
        'best_times' => $bestTimes,
        'token' => $u['auth_token'],
    ];
}

switch ($action) {
    case 'register': {
        $email = strtolower(trim((string)($body['email'] ?? '')));
        $password = (string)($body['password'] ?? '');
        $username = trim((string)($body['username'] ?? ''));
        $avatarId = trim((string)($body['avatar_id'] ?? 'helmet'));
        $car = trim((string)($body['selected_car'] ?? 'crimson'));
        $trail = trim((string)($body['selected_trail'] ?? 'smoke'));

        if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
            respond(['ok' => false, 'message' => 'ایمیل وارد شده معتبر نیست.'], 400);
        }
        if (strlen($password) < 6) {
            respond(['ok' => false, 'message' => 'رمز عبور باید حداقل ۶ کاراکتر باشد.'], 400);
        }
        if ($username === '') {
            $username = explode('@', $email)[0];
        }

        $exists = $pdo->prepare('SELECT id FROM mr_users WHERE email = ? LIMIT 1');
        $exists->execute([$email]);
        if ($exists->fetch()) {
            respond(['ok' => false, 'message' => 'این ایمیل قبلاً ثبت‌نام شده است.'], 409);
        }

        $token = bin2hex(random_bytes(32));
        $hash = password_hash($password, PASSWORD_DEFAULT);
        $ins = $pdo->prepare('INSERT INTO mr_users (email, password_hash, username, avatar_id, selected_car, selected_trail, auth_token) VALUES (?, ?, ?, ?, ?, ?, ?)');
        $ins->execute([$email, $hash, $username, $avatarId, $car, $trail, $token]);

        $uid = (int)$pdo->lastInsertId();
        $uStmt = $pdo->prepare('SELECT * FROM mr_users WHERE id = ?');
        $uStmt->execute([$uid]);
        $user = $uStmt->fetch();
        respond(['ok' => true, 'message' => 'ثبت‌نام با موفقیت انجام شد.', 'user' => userPayload($pdo, $user)]);
    }

    case 'login': {
        $email = strtolower(trim((string)($body['email'] ?? '')));
        $password = (string)($body['password'] ?? '');
        $stmt = $pdo->prepare('SELECT * FROM mr_users WHERE email = ? LIMIT 1');
        $stmt->execute([$email]);
        $user = $stmt->fetch();

        if (!$user || !password_verify($password, $user['password_hash'])) {
            respond(['ok' => false, 'message' => 'ایمیل یا رمز عبور اشتباه است.'], 401);
        }

        $token = bin2hex(random_bytes(32));
        $upd = $pdo->prepare('UPDATE mr_users SET auth_token = ? WHERE id = ?');
        $upd->execute([$token, (int)$user['id']]);
        $user['auth_token'] = $token;
        respond(['ok' => true, 'message' => 'خوش آمدید!', 'user' => userPayload($pdo, $user)]);
    }

    case 'forgot_password': {
        $email = strtolower(trim((string)($body['email'] ?? '')));
        $stmt = $pdo->prepare('SELECT id, username FROM mr_users WHERE email = ? LIMIT 1');
        $stmt->execute([$email]);
        $user = $stmt->fetch();
        if (!$user) {
            respond(['ok' => false, 'message' => 'کاربری با این ایمیل پیدا نشد.'], 404);
        }

        $code = (string)random_int(100000, 999999);
        $expires = date('Y-m-d H:i:s', time() + 900);
        $pdo->prepare('UPDATE mr_users SET reset_code = ?, reset_expires = ? WHERE id = ?')
            ->execute([$code, $expires, (int)$user['id']]);

        $subject = 'کد بازیابی رمز عبور Mini Racer';
        $msg = "سلام {$user['username']}،\n\nکد بازیابی رمز عبور شما در Mini Racer:\n{$code}\n\nاین کد تا ۱۵ دقیقه معتبر است.";
        $headers = "From: {$MAIL_FROM}\r\nContent-Type: text/plain; charset=UTF-8\r\n";
        @mail($email, $subject, $msg, $headers);

        respond(['ok' => true, 'message' => 'کد ۶ رقمی بازیابی به ایمیل شما ارسال شد.']);
    }

    case 'reset_password': {
        $email = strtolower(trim((string)($body['email'] ?? '')));
        $code = trim((string)($body['code'] ?? ''));
        $newPass = (string)($body['new_password'] ?? '');
        if (strlen($newPass) < 6) {
            respond(['ok' => false, 'message' => 'رمز عبور جدید باید حداقل ۶ کاراکتر باشد.'], 400);
        }

        $stmt = $pdo->prepare('SELECT id, reset_code, reset_expires FROM mr_users WHERE email = ? LIMIT 1');
        $stmt->execute([$email]);
        $user = $stmt->fetch();
        if (!$user || $user['reset_code'] !== $code || strtotime((string)$user['reset_expires']) < time()) {
            respond(['ok' => false, 'message' => 'کد بازیابی نامعتبر یا منقضی شده است.'], 400);
        }

        $hash = password_hash($newPass, PASSWORD_DEFAULT);
        $pdo->prepare('UPDATE mr_users SET password_hash = ?, reset_code = NULL, reset_expires = NULL WHERE id = ?')
            ->execute([$hash, (int)$user['id']]);

        respond(['ok' => true, 'message' => 'رمز عبور با موفقیت تغییر یافت. اکنون وارد شوید.']);
    }

    case 'update_profile': {
        $token = trim((string)($body['token'] ?? ''));
        if ($token === '') respond(['ok' => false, 'message' => 'توکن نامعتبر است.'], 401);

        $stmt = $pdo->prepare('SELECT * FROM mr_users WHERE auth_token = ? LIMIT 1');
        $stmt->execute([$token]);
        $user = $stmt->fetch();
        if (!$user) respond(['ok' => false, 'message' => 'نشست کاربری معتبر نیست.'], 401);

        $username = trim((string)($body['username'] ?? $user['username']));
        $avatarId = trim((string)($body['avatar_id'] ?? $user['avatar_id']));
        $car = trim((string)($body['selected_car'] ?? $user['selected_car']));
        $trail = trim((string)($body['selected_trail'] ?? $user['selected_trail']));
        $medalsJson = isset($body['medals']) ? json_encode($body['medals'], JSON_UNESCAPED_UNICODE) : $user['medals_json'];

        $pdo->prepare('UPDATE mr_users SET username = ?, avatar_id = ?, selected_car = ?, selected_trail = ?, medals_json = ? WHERE id = ?')
            ->execute([$username, $avatarId, $car, $trail, $medalsJson, (int)$user['id']]);

        $user['username'] = $username;
        $user['avatar_id'] = $avatarId;
        $user['selected_car'] = $car;
        $user['selected_trail'] = $trail;
        $user['medals_json'] = $medalsJson;

        respond(['ok' => true, 'user' => userPayload($pdo, $user)]);
    }

    case 'get_leaderboard': {
        $track = trim((string)($_GET['track'] ?? ''));
        if ($track === '') respond(['ok' => false, 'entries' => []]);

        $stmt = $pdo->prepare('SELECT player_name AS player, time_ms, car_id AS car, avatar_id FROM mr_records WHERE track_id = ? ORDER BY time_ms ASC LIMIT 50');
        $stmt->execute([$track]);
        $entries = $stmt->fetchAll();

        $gStmt = $pdo->prepare('SELECT player_name AS player, time_ms, car_id AS car, avatar_id, ghost_json FROM mr_records WHERE track_id = ? AND ghost_json IS NOT NULL ORDER BY time_ms ASC LIMIT 1');
        $gStmt->execute([$track]);
        $topRow = $gStmt->fetch();
        $topGhost = null;
        if ($topRow && $topRow['ghost_json']) {
            $frames = json_decode($topRow['ghost_json'], true) ?: [];
            $topGhost = [
                'player' => $topRow['player'],
                'time_ms' => (int)$topRow['time_ms'],
                'car' => $topRow['car'],
                'avatar_id' => $topRow['avatar_id'],
                'frames' => $frames,
            ];
        }

        respond(['ok' => true, 'entries' => $entries, 'top_ghost' => $topGhost]);
    }

    case 'submit_score': {
        $track = trim((string)($body['track'] ?? ''));
        $player = trim((string)($body['player'] ?? 'راننده'));
        $timeMs = (int)($body['time_ms'] ?? 0);
        $car = trim((string)($body['car'] ?? 'crimson'));
        $avatarId = trim((string)($body['avatar_id'] ?? 'helmet'));
        $token = trim((string)($body['token'] ?? ''));
        $ghost = $body['ghost'] ?? [];

        if ($track === '' || $timeMs <= 0) {
            respond(['ok' => false, 'message' => 'داده رکورد نامعتبر است.'], 400);
        }

        $userId = null;
        if ($token !== '') {
            $uStmt = $pdo->prepare('SELECT id FROM mr_users WHERE auth_token = ? LIMIT 1');
            $uStmt->execute([$token]);
            if ($uRow = $uStmt->fetch()) {
                $userId = (int)$uRow['id'];
            }
        }

        $ghostJson = is_array($ghost) && count($ghost) > 0 ? json_encode($ghost) : null;
        $chk = $pdo->prepare('SELECT id, time_ms FROM mr_records WHERE track_id = ? AND player_name = ? LIMIT 1');
        $chk->execute([$track, $player]);
        $existing = $chk->fetch();

        if ($existing) {
            if ($timeMs < (int)$existing['time_ms']) {
                $pdo->prepare('UPDATE mr_records SET user_id = COALESCE(?, user_id), avatar_id = ?, car_id = ?, time_ms = ?, ghost_json = COALESCE(?, ghost_json) WHERE id = ?')
                    ->execute([$userId, $avatarId, $car, $timeMs, $ghostJson, (int)$existing['id']]);
            }
        } else {
            $pdo->prepare('INSERT INTO mr_records (user_id, track_id, player_name, avatar_id, car_id, time_ms, ghost_json) VALUES (?, ?, ?, ?, ?, ?, ?)')
                ->execute([$userId, $track, $player, $avatarId, $car, $timeMs, $ghostJson]);
        }

        $rStmt = $pdo->prepare('SELECT COUNT(*) + 1 AS rk FROM mr_records WHERE track_id = ? AND time_ms < ?');
        $rStmt->execute([$track, $timeMs]);
        $rank = (int)$rStmt->fetch()['rk'];

        $tStmt = $pdo->prepare('SELECT COUNT(*) AS tot FROM mr_records WHERE track_id = ?');
        $tStmt->execute([$track]);
        $total = (int)$tStmt->fetch()['tot'];

        respond(['ok' => true, 'rank' => $rank, 'total' => $total]);
    }

    default:
        respond(['ok' => false, 'message' => 'Action not supported'], 404);
}
