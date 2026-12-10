<?php
declare(strict_types=1);
@ini_set('display_errors', '0');
header('X-Content-Type-Options: nosniff');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store, no-cache, must-revalidate, max-age=0');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

const MR_DB_HOST = 'localhost';
const MR_DB_NAME = 'arefazad_database';
const MR_DB_USER = 'arefazad_racer';
const MR_DB_PASS = 'Mr@2026Racer#91';

const MR_CACHE_DIR = __DIR__ . '/data/cache';

function mr_cache_path(string $key): string {
    $safe = preg_replace('/[^a-zA-Z0-9_\-]/', '_', $key);
    return MR_CACHE_DIR . '/' . $safe . '.json';
}

function mr_cache_get(string $key, int $ttl): ?array {
    $path = mr_cache_path($key);
    if (!is_file($path)) return null;
    $mtime = @filemtime($path);
    if ($mtime === false || (time() - $mtime) > $ttl) return null;
    $raw = @file_get_contents($path);
    if (!is_string($raw) || $raw === '') return null;
    $decoded = json_decode($raw, true);
    return is_array($decoded) ? $decoded : null;
}

function mr_cache_set(string $key, array $data): void {
    if (!is_dir(MR_CACHE_DIR)) {
        @mkdir(MR_CACHE_DIR, 0755, true);
    }
    $path = mr_cache_path($key);
    $tmp = $path . '.' . getmypid() . '.tmp';
    $json = json_encode($data, JSON_UNESCAPED_UNICODE);
    if ($json !== false && @file_put_contents($tmp, $json, LOCK_EX) !== false) {
        @rename($tmp, $path);
    } else {
        @unlink($tmp);
    }
}

function mr_cache_del(string $key): void {
    $path = mr_cache_path($key);
    if (is_file($path)) @unlink($path);
}

function mr_cache_del_prefix(string $prefix): void {
    $safe = preg_replace('/[^a-zA-Z0-9_\-]/', '_', $prefix);
    $files = @glob(MR_CACHE_DIR . '/' . $safe . '*.json');
    if (is_array($files)) {
        foreach ($files as $f) {
            if (is_file($f)) @unlink($f);
        }
    }
}

function mr_avatar_url(?int $userId, ?string $b64): ?string {
    if (!is_string($b64) || $b64 === '') return null;
    if (str_starts_with($b64, 'http://') || str_starts_with($b64, 'https://')) return $b64;
    $raw = $b64;
    if (str_starts_with($raw, 'data:')) {
        $comma = strpos($raw, ',');
        if ($comma !== false) $raw = substr($raw, $comma + 1);
    }
    $bytes = base64_decode($raw, true);
    if ($bytes === false || $bytes === '') return null;
    $dir = __DIR__ . '/avatars';
    if (!is_dir($dir)) @mkdir($dir, 0755, true);
    $name = 'u_' . ($userId ?? 0) . '_' . substr(md5($b64), 0, 8) . '.jpg';
    $path = $dir . '/' . $name;
    if (!is_file($path)) {
        @file_put_contents($path, $bytes, LOCK_EX);
    }
    return 'https://arefazad.ir/mini-racer/avatars/' . $name;
}

function mr_json_out(array $payload, int $code = 200): void {
    http_response_code($code);
    echo json_encode($payload, JSON_UNESCAPED_UNICODE);
    exit;
}

function mr_clean_track(string $track): string {
    $clean = preg_replace('/[^a-zA-Z0-9_\-]/', '', $track);
    return $clean ?: 'daily_' . date('Y-m-d');
}

function mr_load_json(string $file): array {
    if (!file_exists($file)) return [];
    $raw = @file_get_contents($file);
    $decoded = $raw ? json_decode($raw, true) : null;
    return is_array($decoded) ? $decoded : [];
}

function mr_compute_driver_tier(int $medals): string {
    if ($medals >= 60) return 'افسانه‌ای';
    if ($medals >= 30) return 'حرفه‌ای';
    if ($medals >= 15) return 'کاربلد';
    if ($medals >= 6) return 'مبتدی';
    return 'تازه‌کار';
}

function mr_sum_medals($medals): int {
    if (!is_array($medals)) return 0;
    $sum = 0;
    foreach ($medals as $v) {
        $sum += max(0, (int)$v);
    }
    return $sum;
}

function mr_clean_device_hash(string $raw): string {
    $h = strtolower(trim($raw));
    return preg_match('/^[a-f0-9]{16,64}$/', $h) ? $h : '';
}

function mr_format_remaining(int $secs): string {
    if ($secs <= 60) return 'کمتر از ۱ دقیقه';
    $days = intdiv($secs, 86400);
    $hours = intdiv($secs % 86400, 3600);
    $mins = intdiv($secs % 3600, 60);
    if ($days > 0) {
        return $hours > 0 ? "{$days} روز و {$hours} ساعت" : "{$days} روز";
    }
    if ($hours > 0) {
        return $mins > 0 ? "{$hours} ساعت و {$mins} دقیقه" : "{$hours} ساعت";
    }
    return "{$mins} دقیقه";
}

function mr_check_device_and_user_ban(PDO $pdo, string $deviceHash, ?int $userId = null): void {
    $now = time();
    if ($deviceHash !== '') {
        $bStmt = $pdo->prepare("SELECT id, reason, ban_until FROM mr_banned_devices WHERE device_hash = ? LIMIT 1");
        $bStmt->execute([$deviceHash]);
        $bRow = $bStmt->fetch();
        if ($bRow) {
            $banUntil = (int)($bRow['ban_until'] ?? 0);
            if ($banUntil > 0 && $banUntil <= $now) {
                try {
                    $pdo->prepare("DELETE FROM mr_banned_devices WHERE id = ?")->execute([$bRow['id']]);
                } catch (Throwable $e) {}
            } else {
                $rem = $banUntil > 0 ? ($banUntil - $now) : 0;
                $reason = trim((string)($bRow['reason'] ?? ''));
                $msg = $banUntil > 0
                    ? 'دستگاه شما تا ' . mr_format_remaining($rem) . ' دیگر از چت محروم شده است.'
                    : 'دستگاه شما به دلیل نقض قوانین از چت محروم شده است.';
                if ($reason !== '') $msg .= ' (دلیل: ' . $reason . ')';
                mr_json_out([
                    'ok' => false,
                    'error' => 'device_banned',
                    'ban_until' => $banUntil,
                    'remaining_seconds' => $rem,
                    'message' => $msg,
                ], 403);
            }
        }
    }
    if ($userId !== null && $userId > 0) {
        $uStmt = $pdo->prepare("SELECT is_banned, ban_until, ban_reason, device_hash FROM mr_users WHERE id = ? LIMIT 1");
        $uStmt->execute([$userId]);
        $row = $uStmt->fetch();
        if ($row && (int)($row['is_banned'] ?? 0) === 1) {
            $banUntil = (int)($row['ban_until'] ?? 0);
            if ($banUntil > 0 && $banUntil <= $now) {
                try {
                    $pdo->prepare("UPDATE mr_users SET is_banned = 0, ban_until = 0, ban_reason = NULL WHERE id = ?")->execute([$userId]);
                } catch (Throwable $e) {}
            } else {
                $rem = $banUntil > 0 ? ($banUntil - $now) : 0;
                $reason = trim((string)($row['ban_reason'] ?? ''));
                $msg = $banUntil > 0
                    ? 'شما تا ' . mr_format_remaining($rem) . ' دیگر از چت محروم شده‌اید.'
                    : 'شما از چت محروم شده‌اید.';
                if ($reason !== '') $msg .= ' (دلیل: ' . $reason . ')';
                mr_json_out([
                    'ok' => false,
                    'error' => 'account_banned',
                    'ban_until' => $banUntil,
                    'remaining_seconds' => $rem,
                    'message' => $msg,
                ], 403);
            }
        }
        if ($row && $deviceHash !== '' && ($row['device_hash'] ?? '') !== $deviceHash) {
            try {
                $upd = $pdo->prepare("UPDATE mr_users SET device_hash = ? WHERE id = ?");
                $upd->execute([$deviceHash, $userId]);
            } catch (Throwable $e) {}
        }
    }
}

function mr_db(): PDO {
    static $pdo = null;
    if ($pdo instanceof PDO) {
        return $pdo;
    }
    try {
        $dsn = 'mysql:host=' . MR_DB_HOST . ';dbname=' . MR_DB_NAME . ';charset=utf8mb4';
        $pdo = new PDO($dsn, MR_DB_USER, MR_DB_PASS, [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES => false,
        ]);
        $schemaMarker = __DIR__ . '/data/.schema_v4';
        if (!file_exists($schemaMarker)) {
            mr_ensure_schema_and_migrate($pdo);
            try {
                $pdo->exec("
                    UPDATE mr_users
                    SET driver_tier = CASE
                        WHEN total_medals >= 60 THEN 'افسانه‌ای'
                        WHEN total_medals >= 30 THEN 'حرفه‌ای'
                        WHEN total_medals >= 15 THEN 'کاربلد'
                        WHEN total_medals >= 6 THEN 'مبتدی'
                        ELSE 'تازه‌کار'
                    END
                ");
                $pdo->exec("UPDATE mr_users SET is_premium = 1 WHERE LOWER(email) LIKE 'fortest%' OR LOWER(username) = 'fortest'");
                mr_cache_del('hangout_feed_0');
            } catch (Throwable $e) {}
            if (!is_dir(__DIR__ . '/data')) @mkdir(__DIR__ . '/data', 0755, true);
            if (!is_dir(MR_CACHE_DIR)) @mkdir(MR_CACHE_DIR, 0755, true);
            @file_put_contents($schemaMarker, (string)time());
        }
        return $pdo;
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'db_connection_failed', 'message' => 'خطا در اتصال به دیتابیس'], 500);
    }
}

function mr_ensure_schema_and_migrate(PDO $pdo): void {
    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_users (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            email VARCHAR(191) NOT NULL,
            username VARCHAR(32) NOT NULL,
            password_hash VARCHAR(255) NOT NULL,
            avatar_id VARCHAR(64) NOT NULL DEFAULT 'helmet',
            avatar_photo MEDIUMTEXT NULL,
            selected_car VARCHAR(64) NOT NULL DEFAULT 'crimson',
            selected_trail VARCHAR(64) NOT NULL DEFAULT 'smoke',
            medals_json TEXT NULL,
            total_medals INT UNSIGNED NOT NULL DEFAULT 0,
            driver_tier VARCHAR(32) NOT NULL DEFAULT 'دنده یک',
            best_times_json MEDIUMTEXT NULL,
            token VARCHAR(64) NULL,
            reset_code VARCHAR(16) NULL,
            reset_expires INT UNSIGNED NOT NULL DEFAULT 0,
            created_at INT UNSIGNED NOT NULL DEFAULT 0,
            UNIQUE KEY uniq_email (email),
            KEY idx_username (username),
            KEY idx_token (token)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");

    $colChk = $pdo->query("SHOW COLUMNS FROM mr_users LIKE 'total_medals'")->fetch();
    if (!$colChk) {
        $pdo->exec("ALTER TABLE mr_users ADD COLUMN total_medals INT UNSIGNED NOT NULL DEFAULT 0 AFTER medals_json, ADD COLUMN driver_tier VARCHAR(32) NOT NULL DEFAULT 'دنده یک' AFTER total_medals");
    }
    try {
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'is_banned'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN is_banned TINYINT(1) NOT NULL DEFAULT 0 AFTER created_at");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'device_hash'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN device_hash VARCHAR(64) NULL AFTER is_banned, ADD KEY idx_device_hash (device_hash)");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'ban_until'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN ban_until INT UNSIGNED NOT NULL DEFAULT 0 AFTER is_banned");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'ban_reason'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN ban_reason VARCHAR(255) NULL AFTER ban_until");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'is_premium'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN is_premium TINYINT(1) NOT NULL DEFAULT 0 AFTER driver_tier");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_users LIKE 'reset_attempts'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_users ADD COLUMN reset_attempts INT UNSIGNED NOT NULL DEFAULT 0 AFTER reset_expires");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'user_id'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN user_id INT UNSIGNED NULL AFTER id, ADD KEY idx_hangout_uid (user_id)");
        }
    } catch (Throwable $e) {}

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_purchases (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            user_id INT UNSIGNED NOT NULL,
            username VARCHAR(64) NOT NULL,
            sku VARCHAR(64) NOT NULL,
            purchase_token VARCHAR(255) NOT NULL,
            order_id VARCHAR(128) NULL,
            data_signature TEXT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uniq_user_sku (user_id, sku),
            KEY idx_sku (sku)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_banned_devices (
            id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            device_hash VARCHAR(64) NOT NULL,
            reason VARCHAR(255) NOT NULL DEFAULT 'نقض قوانین',
            banned_player VARCHAR(64) NULL,
            ban_until INT UNSIGNED NOT NULL DEFAULT 0,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uniq_device_hash (device_hash)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");
    try {
        if (!$pdo->query("SHOW COLUMNS FROM mr_banned_devices LIKE 'ban_until'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_banned_devices ADD COLUMN ban_until INT UNSIGNED NOT NULL DEFAULT 0 AFTER banned_player");
        }
    } catch (Throwable $e) {}

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_scores (
            id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
            track VARCHAR(64) NOT NULL,
            player VARCHAR(32) NOT NULL,
            user_email VARCHAR(191) NULL,
            time_ms INT UNSIGNED NOT NULL,
            car VARCHAR(64) NOT NULL DEFAULT 'crimson',
            avatar_id VARCHAR(64) NULL,
            ghost_json MEDIUMTEXT NULL,
            updated_at INT UNSIGNED NOT NULL DEFAULT 0,
            KEY idx_track_time (track, time_ms),
            KEY idx_track_email (track, user_email),
            KEY idx_track_player (track, player)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");
    try {
        $pdo->exec("ALTER TABLE mr_scores ADD KEY idx_email_time (user_email, time_ms)");
    } catch (Throwable $e) {}
    try {
        $pdo->exec("ALTER TABLE mr_scores ADD KEY idx_player_time (player, time_ms)");
    } catch (Throwable $e) {}

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_hangout_feed (
            id INT AUTO_INCREMENT PRIMARY KEY,
            player VARCHAR(64) NOT NULL,
            kind VARCHAR(16) NOT NULL DEFAULT 'chat',
            msg_code TINYINT UNSIGNED NOT NULL DEFAULT 0,
            meta VARCHAR(255) NULL,
            message VARCHAR(220) NULL,
            reply_to VARCHAR(64) NULL,
            reply_to_id INT NULL DEFAULT NULL,
            reply_snippet VARCHAR(120) NULL DEFAULT NULL,
            edited_at TIMESTAMP NULL DEFAULT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_hangout_player_kind (player, kind, id),
            INDEX idx_hangout_id (id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");

    try {
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'message'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN message VARCHAR(220) NULL AFTER meta");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'reply_to'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN reply_to VARCHAR(64) NULL AFTER message");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'reply_to_id'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN reply_to_id INT NULL DEFAULT NULL AFTER reply_to");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'reply_snippet'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN reply_snippet VARCHAR(120) NULL DEFAULT NULL AFTER reply_to_id");
        }
        if (!$pdo->query("SHOW COLUMNS FROM mr_hangout_feed LIKE 'edited_at'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_hangout_feed ADD COLUMN edited_at TIMESTAMP NULL DEFAULT NULL AFTER reply_snippet");
        }
    } catch (Throwable $e) {}

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_app_config (
            id TINYINT UNSIGNED PRIMARY KEY DEFAULT 1,
            min_version_code INT NOT NULL DEFAULT 1,
            latest_version_code INT NOT NULL DEFAULT 1,
            latest_version_name VARCHAR(32) NOT NULL DEFAULT '1.0.0',
            update_url VARCHAR(512) NOT NULL DEFAULT 'https://arefazad.ir/mini-racer/',
            update_message VARCHAR(500) NOT NULL DEFAULT 'نسخه جدید Apex Rush با امکانات و پیست‌های تازه منتشر شد!',
            telegram_channel VARCHAR(255) NOT NULL DEFAULT '',
            telegram_group VARCHAR(255) NOT NULL DEFAULT '',
            support_telegram VARCHAR(255) NOT NULL DEFAULT 'https://t.me/Ho33einXD',
            push_notice_json TEXT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");
    try {
        if (!$pdo->query("SHOW COLUMNS FROM mr_app_config LIKE 'push_notice_json'")->fetch()) {
            $pdo->exec("ALTER TABLE mr_app_config ADD COLUMN push_notice_json TEXT NULL AFTER support_telegram");
        }
    } catch (Throwable $e) {}
    $pdo->exec("INSERT IGNORE INTO mr_app_config (id) VALUES (1)");
    $pdo->exec("UPDATE mr_app_config SET telegram_channel = '', telegram_group = '' WHERE id = 1 AND telegram_channel = 'https://t.me/Ho33einXD' AND telegram_group = 'https://t.me/Ho33einXD'");

    $pdo->exec("
        CREATE TABLE IF NOT EXISTS mr_announcements (
            id INT AUTO_INCREMENT PRIMARY KEY,
            title VARCHAR(120) NOT NULL,
            body VARCHAR(600) NOT NULL,
            badge VARCHAR(32) NOT NULL DEFAULT 'خبر',
            is_pinned TINYINT(1) NOT NULL DEFAULT 0,
            is_active TINYINT(1) NOT NULL DEFAULT 1,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ");
    $annCount = (int)$pdo->query("SELECT COUNT(*) FROM mr_announcements")->fetchColumn();
    if ($annCount === 0) {
        $stmtAnn = $pdo->prepare("INSERT INTO mr_announcements (title, body, badge, is_pinned, is_active) VALUES (?, ?, ?, 1, 1)");
        $stmtAnn->execute([
            'به Apex Rush خوش آمدید! 🏁',
            'هر روز در چالش روزانه و هفتگی شرکت کنید، رکورد بزنید، مدال بگیرید و در پاتوق با بقیه راننده‌ها کل‌کل کنید!',
            'خوش‌آمد',
        ]);
    }
    $dataDir = __DIR__ . '/data';
    $markerFile = $dataDir . '/.mysql_migrated';
    if (file_exists($markerFile) || !is_dir($dataDir)) {
        return;
    }

    $hasUsers = (int)$pdo->query("SELECT COUNT(*) FROM mr_users")->fetchColumn() > 0;
    $hasScores = (int)$pdo->query("SELECT COUNT(*) FROM mr_scores")->fetchColumn() > 0;
    if ($hasUsers || $hasScores) {
        @file_put_contents($markerFile, (string)time());
        return;
    }

    $pdo->beginTransaction();
    try {
        $users = mr_load_json($dataDir . '/users.json');
        if (!empty($users)) {
            $insU = $pdo->prepare("
                INSERT IGNORE INTO mr_users
                    (email, username, password_hash, avatar_id, avatar_photo, selected_car, selected_trail, medals_json, total_medals, driver_tier, best_times_json, token, reset_code, reset_expires, created_at)
                VALUES
                    (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ");
            foreach ($users as $em => $u) {
                if (!is_array($u)) continue;
                $email = strtolower(trim((string)($u['email'] ?? $em)));
                if ($email === '') continue;
                $medalsArr = is_array($u['medals'] ?? null) ? $u['medals'] : [];
                $totMed = mr_sum_medals($medalsArr);
                $insU->execute([
                    $email,
                    mb_substr(trim((string)($u['username'] ?? 'راننده')), 0, 24),
                    (string)($u['password_hash'] ?? ''),
                    preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($u['avatar_id'] ?? 'helmet')) ?: 'helmet',
                    is_string($u['avatar_photo'] ?? null) ? $u['avatar_photo'] : null,
                    preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($u['selected_car'] ?? 'crimson')) ?: 'crimson',
                    preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($u['selected_trail'] ?? 'smoke')) ?: 'smoke',
                    json_encode(empty($medalsArr) ? new stdClass() : $medalsArr, JSON_UNESCAPED_UNICODE),
                    $totMed,
                    mr_compute_driver_tier($totMed),
                    json_encode(is_array($u['best_times'] ?? null) ? $u['best_times'] : new stdClass(), JSON_UNESCAPED_UNICODE),
                    isset($u['token']) ? (string)$u['token'] : null,
                    isset($u['reset_code']) ? (string)$u['reset_code'] : null,
                    (int)($u['reset_expires'] ?? 0),
                    (int)($u['created_at'] ?? time()),
                ]);
            }
        }

        $files = glob($dataDir . '/lb_*.json') ?: [];
        if (!empty($files)) {
            $insS = $pdo->prepare("
                INSERT INTO mr_scores (track, player, user_email, time_ms, car, avatar_id, ghost_json, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ");
            foreach ($files as $file) {
                $trackId = mr_clean_track(preg_replace('/^lb_(.+)\.json$/', '$1', basename($file)));
                $rows = mr_load_json($file);
                foreach ($rows as $r) {
                    if (!is_array($r)) continue;
                    $timeMs = (int)($r['time_ms'] ?? 0);
                    if ($timeMs <= 0) continue;
                    $ghostJson = !empty($r['ghost']) && is_array($r['ghost'])
                        ? json_encode($r['ghost'], JSON_UNESCAPED_UNICODE)
                        : null;
                    $insS->execute([
                        $trackId,
                        mb_substr(trim((string)($r['player'] ?? 'راننده')), 0, 24),
                        isset($r['user_email']) && trim((string)$r['user_email']) !== ''
                            ? strtolower(trim((string)$r['user_email']))
                            : null,
                        $timeMs,
                        preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($r['car'] ?? 'crimson')) ?: 'crimson',
                        isset($r['avatar_id']) ? (preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$r['avatar_id']) ?: null) : null,
                        $ghostJson,
                        (int)($r['updated_at'] ?? time()),
                    ]);
                }
            }
        }
        $pdo->commit();
        @file_put_contents($markerFile, (string)time());
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
    }
}

function mr_fetch_best_times(PDO $pdo, string $username, string $email = ''): array {
    $uname = trim($username);
    $em = strtolower(trim($email));
    $bestTimes = [];
    if ($uname !== '' && $em !== '') {
        $stmt = $pdo->prepare("SELECT track, time_ms FROM mr_scores WHERE player = ? OR user_email = ?");
        $stmt->execute([$uname, $em]);
    } elseif ($uname !== '') {
        $stmt = $pdo->prepare("SELECT track, time_ms FROM mr_scores WHERE player = ?");
        $stmt->execute([$uname]);
    } elseif ($em !== '') {
        $stmt = $pdo->prepare("SELECT track, time_ms FROM mr_scores WHERE user_email = ?");
        $stmt->execute([$em]);
    } else {
        return [];
    }
    foreach ($stmt->fetchAll() as $r) {
        $t = (string)($r['track'] ?? '');
        $ms = (int)($r['time_ms'] ?? 0);
        if ($t !== '' && $ms > 0 && (!isset($bestTimes[$t]) || $ms < $bestTimes[$t])) {
            $bestTimes[$t] = $ms;
        }
    }
    return $bestTimes;
}

function mr_is_admin_user(?array $user): bool {
    if (!$user) return false;
    $email = strtolower(trim((string)($user['email'] ?? '')));
    $uname = strtolower(trim((string)($user['username'] ?? '')));
    return $email === 'ho33einshahryari@gmail.com' && $uname === 'ho33ein17';
}

function mr_is_premium_car(string $car): bool {
    return in_array($car, ['cyber_phantom', 'azure_viper', 'f1_crimson', 'f1_obsidian', 'f1_galaxy'], true);
}

function mr_is_premium_trail(string $trail): bool {
    return $trail === 'premium_plasma';
}

function mr_verify_bazaar_signature(string $originalJson, string $sigB64, string $sku, string $pToken): bool {
    if ($originalJson === '' || $sigB64 === '') return false;
    $sig = base64_decode($sigB64, true);
    if ($sig === false || $sig === '') return false;
    $keys = [
        "MIHNMA0GCSqGSIb3DQEBAQUAA4G7ADCBtwKBrwCJ8eqVar/QY+R7fyYr02s7GQjjKRYvcAxrKMLNFGRRpnjem6Dbi6kg/u/RHAFYaZNREhfgfHqEpPDn6vjKT1P/hCqp1ZN0HeDV7APgBV8Wq2D6lTjdq2pwV4mSuad1UEaELwuYMIWpT7U0QH5tJjUzl4P6ro46lt3YkWajsNg9eslIwYVqG7Uon7EYh0sADpcqwOTjq+cOHt5xeaa0hO4MJjZOVcLNVSKOt6WjnWMCAwEAAQ==",
        "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQCUdIfLSbfHY8SAgxZHJvdbwXa/aCTiVYnrIZE1InpBXir3IXFsbRjCLPXtAtKbpzF4hoapi9Ifj8mPd4BFyN7ByN1Cm9AK22G0bK37EDYxeV6Tov4ONxajBhJMpEFeblt0YwmZlkthb/60xH7FLEQBsKfJK4F708UwtolaGuSMUQIDAQAB",
    ];
    $verified = 0;
    foreach ($keys as $rsaKey) {
        $pem = "-----BEGIN PUBLIC KEY-----\n" . chunk_split($rsaKey, 64, "\n") . "-----END PUBLIC KEY-----\n";
        $pubKey = @openssl_pkey_get_public($pem);
        if ($pubKey && @openssl_verify($originalJson, $sig, $pubKey, OPENSSL_ALGO_SHA1) === 1) {
            $verified = 1;
            break;
        }
    }
    if ($verified !== 1) return false;
    $data = json_decode($originalJson, true);
    if (!is_array($data)) return false;
    return ((string)($data['productId'] ?? '') === $sku) && ((string)($data['purchaseToken'] ?? '') === $pToken);
}

function mr_require_admin(PDO $pdo, array $body): array {
    $token = trim((string)($body['token'] ?? ''));
    if ($token === '') {
        mr_json_out(['ok' => false, 'error' => 'unauthorized', 'message' => 'احراز هویت نشده'], 401);
    }
    $stmt = $pdo->prepare("SELECT id, username, email FROM mr_users WHERE token = ? LIMIT 1");
    $stmt->execute([$token]);
    $u = $stmt->fetch();
    if (!$u || !mr_is_admin_user($u)) {
        mr_json_out(['ok' => false, 'error' => 'forbidden', 'message' => 'شما دسترسی مدیریت ندارید.'], 403);
    }
    return $u;
}

function mr_user_payload(array $u, ?array $precomputedBestTimes = null): array {
    $medals = is_string($u['medals_json'] ?? null) ? json_decode($u['medals_json'], true) : ($u['medals'] ?? []);
    if (!is_array($medals)) $medals = [];
    $bestTimes = $precomputedBestTimes ?? mr_fetch_best_times(mr_db(), (string)($u['username'] ?? ''), (string)($u['email'] ?? ''));
    $totalMedals = mr_sum_medals($medals);
    return [
        'email' => $u['email'] ?? '',
        'username' => $u['username'] ?? 'راننده',
        'avatar_id' => $u['avatar_id'] ?? 'helmet',
        'avatar_photo' => $u['avatar_photo'] ?? null,
        'selected_car' => $u['selected_car'] ?? 'crimson',
        'selected_trail' => $u['selected_trail'] ?? 'smoke',
        'medals' => empty($medals) ? new stdClass() : $medals,
        'total_medals' => $totalMedals,
        'driver_tier' => mr_compute_driver_tier($totalMedals),
        'best_times' => empty($bestTimes) ? new stdClass() : $bestTimes,
        'token' => $u['token'] ?? '',
        'is_admin' => mr_is_admin_user($u),
        'is_premium' => ((int)($u['is_premium'] ?? 0) === 1),
    ];
}

function mr_merge_aliases_for_track(PDO $pdo, string $track, array $aliases, string $targetPlayer, ?string $avatarId, ?string $userEmail = null): ?int {
    $aliasLower = [];
    foreach ($aliases as $a) {
        $s = mb_strtolower(trim((string)$a));
        if ($s !== '') $aliasLower[$s] = true;
    }
    $targetLower = mb_strtolower(trim($targetPlayer));
    if ($targetLower !== '') {
        $aliasLower[$targetLower] = true;
    }
    $emailLower = $userEmail ? strtolower(trim($userEmail)) : null;

    $conds = [];
    $params = [$track];
    if ($emailLower !== null && $emailLower !== '') {
        $conds[] = "LOWER(user_email) = ?";
        $params[] = $emailLower;
    }
    if (!empty($aliasLower)) {
        $aliasKeys = array_slice(array_keys($aliasLower), 0, 4);
        $ph = implode(',', array_fill(0, count($aliasKeys), '?'));
        if ($emailLower !== null && $emailLower !== '') {
            $conds[] = "(LOWER(player) IN ($ph) AND ((user_email IS NULL AND NOT EXISTS (SELECT 1 FROM mr_users u2 WHERE LOWER(u2.username) = LOWER(mr_scores.player))) OR LOWER(user_email) = ?))";
            foreach ($aliasKeys as $ak) $params[] = $ak;
            $params[] = $emailLower;
        } else {
            $conds[] = "(LOWER(player) IN ($ph) AND user_email IS NULL AND NOT EXISTS (SELECT 1 FROM mr_users u2 WHERE LOWER(u2.username) = LOWER(mr_scores.player)))";
            foreach ($aliasKeys as $ak) $params[] = $ak;
        }
    }
    if (empty($conds)) return null;

    $sql = "SELECT * FROM mr_scores WHERE track = ? AND (" . implode(' OR ', $conds) . ") ORDER BY time_ms ASC";
    $stmt = $pdo->prepare($sql);
    $stmt->execute($params);
    $matches = $stmt->fetchAll();
    if (empty($matches)) return null;

    $best = $matches[0];
    $upd = $pdo->prepare("UPDATE mr_scores SET player = ?, avatar_id = COALESCE(?, avatar_id), user_email = COALESCE(?, user_email) WHERE id = ?");
    $upd->execute([$targetPlayer, $avatarId, $emailLower, $best['id']]);

    if (count($matches) > 1) {
        $ids = array_map(fn($r) => (int)$r['id'], array_slice($matches, 1));
        $delPh = implode(',', array_fill(0, count($ids), '?'));
        $pdo->prepare("DELETE FROM mr_scores WHERE id IN ($delPh)")->execute($ids);
    }

    return (int)$best['time_ms'];
}

function mr_merge_aliases_across_tracks(PDO $pdo, array $aliases, string $targetPlayer, ?string $avatarId, ?string $userEmail = null): array {
    $tracks = $pdo->query("SELECT DISTINCT track FROM mr_scores")->fetchAll(PDO::FETCH_COLUMN);
    $bestTimes = [];
    foreach ($tracks as $track) {
        $t = mr_merge_aliases_for_track($pdo, (string)$track, $aliases, $targetPlayer, $avatarId, $userEmail);
        if ($t !== null && $t > 0) {
            $bestTimes[(string)$track] = $t;
        }
    }
    return $bestTimes;
}

$pdo = mr_db();
$action = $_GET['action'] ?? ($_POST['action'] ?? 'get_leaderboard');
$rawInput = file_get_contents('php://input');
$body = $rawInput ? (json_decode($rawInput, true) ?: []) : [];

if ($action === 'register') {
    $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
    mr_check_device_and_user_ban($pdo, $deviceHash);

    $email = strtolower(trim((string)($body['email'] ?? '')));
    $password = (string)($body['password'] ?? '');
    $username = trim((string)($body['username'] ?? ''));
    $avatarId = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['avatar_id'] ?? 'helmet')) ?: 'helmet';
    $car = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['selected_car'] ?? 'crimson')) ?: 'crimson';
    $trail = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['selected_trail'] ?? 'smoke')) ?: 'smoke';

    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
        mr_json_out(['ok' => false, 'message' => 'ایمیل وارد شده معتبر نیست.'], 400);
    }
    if (strlen($password) < 6) {
        mr_json_out(['ok' => false, 'message' => 'رمز عبور باید حداقل ۶ کاراکتر باشد.'], 400);
    }
    if ($username === '') {
        $base = preg_replace('/[^a-zA-Z0-9]/', '', explode('@', $email)[0]) ?: 'Racer';
        $username = substr($base, 0, 12);
        while (strlen($username) < 3) $username .= (string)random_int(0, 9);
    } elseif (!preg_match('/^[a-zA-Z0-9]{3,16}$/', $username)) {
        mr_json_out(['ok' => false, 'message' => 'نام کاربری باید فقط شامل حروف انگلیسی و عدد (۳ تا ۱۶ کاراکتر) باشد.'], 400);
    }
    if (mr_is_premium_car($car)) $car = 'f1_standard';
    if (mr_is_premium_trail($trail)) $trail = 'smoke';
    $aliases = is_array($body['aliases'] ?? null) ? array_slice($body['aliases'], 0, 3) : [];

    $stmt = $pdo->prepare("SELECT id FROM mr_users WHERE email = ? LIMIT 1");
    $stmt->execute([$email]);
    if ($stmt->fetch()) {
        mr_json_out(['ok' => false, 'message' => 'این ایمیل قبلاً ثبت‌نام شده است.'], 409);
    }

    $stmtU = $pdo->prepare("SELECT id FROM mr_users WHERE LOWER(username) = LOWER(?) LIMIT 1");
    $stmtU->execute([$username]);
    if ($stmtU->fetch()) {
        mr_json_out(['ok' => false, 'message' => 'این نام کاربری قبلاً انتخاب شده است. نام دیگری وارد کنید.'], 409);
    }

    $pdo->beginTransaction();
    try {
        $mergedTimes = mr_merge_aliases_across_tracks($pdo, $aliases, $username, $avatarId, $email);
        $token = bin2hex(random_bytes(24));
        $now = time();
        $ins = $pdo->prepare("
            INSERT INTO mr_users (email, username, password_hash, avatar_id, avatar_photo, selected_car, selected_trail, medals_json, total_medals, driver_tier, best_times_json, token, reset_code, reset_expires, created_at, device_hash)
            VALUES (?, ?, ?, ?, NULL, ?, ?, '{}', 0, 'دنده یک', ?, ?, NULL, 0, ?, ?)
        ");
        $ins->execute([
            $email,
            $username,
            password_hash($password, PASSWORD_DEFAULT),
            $avatarId,
            $car,
            $trail,
            json_encode(empty($mergedTimes) ? new stdClass() : $mergedTimes, JSON_UNESCAPED_UNICODE),
            $token,
            $now,
            $deviceHash !== '' ? $deviceHash : null,
        ]);
        $pdo->commit();

        $uStmt = $pdo->prepare("SELECT * FROM mr_users WHERE email = ? LIMIT 1");
        $uStmt->execute([$email]);
        $userRow = $uStmt->fetch();
        mr_json_out(['ok' => true, 'message' => 'ثبت‌نام با موفقیت انجام شد.', 'user' => mr_user_payload($userRow)]);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        mr_json_out(['ok' => false, 'message' => 'خطا در ثبت‌نام'], 500);
    }
}

if ($action === 'login') {
    $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
    mr_check_device_and_user_ban($pdo, $deviceHash);

    $email = strtolower(trim((string)($body['email'] ?? '')));
    $password = (string)($body['password'] ?? '');
    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];

    $stmt = $pdo->prepare("SELECT * FROM mr_users WHERE email = ? LIMIT 1");
    $stmt->execute([$email]);
    $u = $stmt->fetch();
    if (!$u || !password_verify($password, (string)$u['password_hash'])) {
        mr_json_out(['ok' => false, 'message' => 'ایمیل یا رمز عبور اشتباه است.'], 401);
    }
    mr_check_device_and_user_ban($pdo, $deviceHash, (int)$u['id']);

    $token = bin2hex(random_bytes(24));
    $uname = (string)($u['username'] ?? 'راننده');
    $avId = (string)($u['avatar_id'] ?? 'helmet');

    $pdo->beginTransaction();
    try {
        mr_merge_aliases_across_tracks($pdo, $aliases, $uname, $avId, $email);
        $bestTimes = mr_fetch_best_times($pdo, $uname, $email);
        $bestJson = json_encode(empty($bestTimes) ? new stdClass() : $bestTimes, JSON_UNESCAPED_UNICODE);
        $upd = $pdo->prepare("UPDATE mr_users SET token = ?, best_times_json = ?, device_hash = COALESCE(NULLIF(?, ''), device_hash) WHERE id = ?");
        $upd->execute([$token, $bestJson, $deviceHash, $u['id']]);
        $pdo->commit();

        $u['token'] = $token;
        $u['best_times_json'] = $bestJson;
        mr_json_out(['ok' => true, 'message' => 'خوش آمدید!', 'user' => mr_user_payload($u)]);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        mr_json_out(['ok' => false, 'message' => 'خطا در ورود'], 500);
    }
}

if ($action === 'forgot_password') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $stmt = $pdo->prepare("SELECT id, username, reset_expires FROM mr_users WHERE email = ? LIMIT 1");
    $stmt->execute([$email]);
    $u = $stmt->fetch();
    if (!$u) {
        mr_json_out(['ok' => false, 'message' => 'کاربری با این ایمیل پیدا نشد.'], 404);
    }
    if ((int)($u['reset_expires'] ?? 0) > (time() + 840)) {
        mr_json_out(['ok' => false, 'message' => 'لطفاً ۶۰ ثانیه صبر کرده و دوباره درخواست دهید.'], 429);
    }
    $code = (string)random_int(100000, 999999);
    $pdo->prepare("UPDATE mr_users SET reset_code = ?, reset_expires = ?, reset_attempts = 0 WHERE id = ?")
        ->execute([$code, time() + 900, $u['id']]);

    $subject = 'کد بازیابی رمز عبور Apex Rush';
    $msg = "سلام {$u['username']}،\n\nکد بازیابی رمز عبور شما در Apex Rush:\n{$code}\n\nاین کد تا ۱۵ دقیقه معتبر است.";
    $headers = "From: noreply@arefazad.ir\r\nContent-Type: text/plain; charset=UTF-8\r\n";
    @mail($email, $subject, $msg, $headers);

    mr_json_out(['ok' => true, 'message' => 'کد ۶ رقمی بازیابی به ایمیل شما ارسال شد.']);
}

if ($action === 'reset_password') {
    $email = strtolower(trim((string)($body['email'] ?? '')));
    $code = trim((string)($body['code'] ?? ''));
    $newPass = (string)($body['new_password'] ?? '');

    if (strlen($newPass) < 6) {
        mr_json_out(['ok' => false, 'message' => 'رمز عبور جدید باید حداقل ۶ کاراکتر باشد.'], 400);
    }

    $stmt = $pdo->prepare("SELECT id, reset_code, reset_expires, reset_attempts FROM mr_users WHERE email = ? LIMIT 1");
    $stmt->execute([$email]);
    $u = $stmt->fetch();
    if (!$u) {
        mr_json_out(['ok' => false, 'message' => 'کاربر یافت نشد.'], 400);
    }
    $attempts = (int)($u['reset_attempts'] ?? 0);
    if ($attempts >= 5 || (int)($u['reset_expires'] ?? 0) < time()) {
        $pdo->prepare("UPDATE mr_users SET reset_code = NULL, reset_expires = 0, reset_attempts = 0 WHERE id = ?")->execute([$u['id']]);
        mr_json_out(['ok' => false, 'message' => 'کد منقضی شده یا تعداد تلاش‌های اشتباه بیش از حد مجاز است. لطفاً کد جدید درخواست کنید.'], 429);
    }
    if ((string)($u['reset_code'] ?? '') !== $code) {
        $pdo->prepare("UPDATE mr_users SET reset_attempts = reset_attempts + 1 WHERE id = ?")->execute([$u['id']]);
        mr_json_out(['ok' => false, 'message' => 'کد بازیابی اشتباه است.'], 400);
    }

    $pdo->prepare("UPDATE mr_users SET password_hash = ?, reset_code = NULL, reset_expires = 0, reset_attempts = 0, token = '' WHERE id = ?")
        ->execute([password_hash($newPass, PASSWORD_DEFAULT), $u['id']]);

    mr_json_out(['ok' => true, 'message' => 'رمز عبور با موفقیت تغییر یافت. اکنون وارد شوید.']);
}

if ($action === 'update_profile') {
    $token = trim((string)($body['token'] ?? ''));
    if ($token === '') {
        mr_json_out(['ok' => false, 'message' => 'توکن نامعتبر است.'], 401);
    }

    $stmt = $pdo->prepare("SELECT * FROM mr_users WHERE token = ? LIMIT 1");
    $stmt->execute([$token]);
    $u = $stmt->fetch();
    if (!$u) {
        mr_json_out(['ok' => false, 'message' => 'نشست کاربری معتبر نیست.'], 401);
    }
    $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
    mr_check_device_and_user_ban($pdo, $deviceHash, (int)$u['id']);

    $oldName = (string)($u['username'] ?? '');
    $newName = $oldName;
    if (!empty($body['username'])) {
        $newName = trim((string)$body['username']);
        if (!preg_match('/^[a-zA-Z0-9]{3,16}$/', $newName)) {
            mr_json_out(['ok' => false, 'message' => 'نام کاربری باید فقط شامل حروف انگلیسی و عدد (۳ تا ۱۶ کاراکتر) باشد.'], 400);
        }
        $chk = $pdo->prepare("SELECT id FROM mr_users WHERE LOWER(username) = LOWER(?) AND id != ? LIMIT 1");
        $chk->execute([$newName, $u['id']]);
        if ($chk->fetch()) {
            mr_json_out(['ok' => false, 'message' => 'این نام کاربری قبلاً انتخاب شده است.'], 409);
        }
    }

    $isPremUser = ((int)($u['is_premium'] ?? 0) === 1);
    $avatarId = !empty($body['avatar_id'])
        ? (preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['avatar_id']) ?: 'helmet')
        : (string)$u['avatar_id'];
    $avatarPhoto = $u['avatar_photo'];
    if (array_key_exists('avatar_photo', $body)) {
        $photo = $body['avatar_photo'];
        $avatarPhoto = is_string($photo) && strlen($photo) <= 120000 ? $photo : null;
    }
    $car = !empty($body['selected_car'])
        ? (preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['selected_car']) ?: 'f1_standard')
        : (string)$u['selected_car'];
    if (!$isPremUser && mr_is_premium_car($car)) {
        $car = 'f1_standard';
    }
    $trail = !empty($body['selected_trail'])
        ? (preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)$body['selected_trail']) ?: 'smoke')
        : (string)$u['selected_trail'];
    if (!$isPremUser && mr_is_premium_trail($trail)) {
        $trail = 'smoke';
    }

    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];
    $needsAliasMerge = ($newName !== $oldName) || !empty($aliases);
    $allAliases = $needsAliasMerge
        ? array_values(array_unique(array_filter(array_merge($aliases, [$oldName]))))
        : [];

    $pdo->beginTransaction();
    try {
        if ($needsAliasMerge) {
            mr_merge_aliases_across_tracks($pdo, $allAliases, $newName, $avatarId, (string)$u['email']);
        }
        $bestTimes = mr_fetch_best_times($pdo, $newName, (string)$u['email']);
        $bestJson = json_encode(empty($bestTimes) ? new stdClass() : $bestTimes, JSON_UNESCAPED_UNICODE);

        $medalsJson = $u['medals_json'];
        $medalsArr = is_string($medalsJson) ? json_decode($medalsJson, true) : [];
        if (!is_array($medalsArr)) $medalsArr = [];
        if (is_array($body['medals'] ?? null)) {
            $cleanMedals = [];
            foreach (array_slice($body['medals'], 0, 60, true) as $k => $v) {
                $tk = (string)$k;
                if (!preg_match('/^(stage_[1-9]|daily_\d{4}-\d{2}-\d{2}|weekly_\d+|drift_arena|always_gp|always_neon|always_turbo)$/', $tk)) continue;
                $isOnlineTrack = !str_starts_with($tk, 'stage_');
                if ($isOnlineTrack && !isset($bestTimes[$tk])) {
                    // Preserve already-earned server medal if present, but reject unverified online track medals
                    if (isset($medalsArr[$tk])) {
                        $cleanMedals[$tk] = max(0, min(3, (int)$medalsArr[$tk]));
                    }
                    continue;
                }
                $val = max(0, min(3, (int)$v));
                if ($val > 0) $cleanMedals[$tk] = $val;
            }
            $medalsArr = $cleanMedals;
            $medalsJson = json_encode(empty($medalsArr) ? new stdClass() : $medalsArr, JSON_UNESCAPED_UNICODE);
        }
        $totalMedals = mr_sum_medals($medalsArr);
        $driverTier = mr_compute_driver_tier($totalMedals);

        $upd = $pdo->prepare("
            UPDATE mr_users
            SET username = ?, avatar_id = ?, avatar_photo = ?, selected_car = ?, selected_trail = ?, medals_json = ?, total_medals = ?, driver_tier = ?, best_times_json = ?
            WHERE id = ?
        ");
        $upd->execute([$newName, $avatarId, $avatarPhoto, $car, $trail, $medalsJson, $totalMedals, $driverTier, $bestJson, $u['id']]);
        $pdo->commit();

        $u['username'] = $newName;
        $u['avatar_id'] = $avatarId;
        $u['avatar_photo'] = $avatarPhoto;
        $u['selected_car'] = $car;
        $u['selected_trail'] = $trail;
        $u['medals_json'] = $medalsJson;
        $u['best_times_json'] = $bestJson;
        if ($newName !== $oldName || array_key_exists('avatar_photo', $body)) {
            mr_cache_del('hangout_feed_0');
        }
        if ($newName !== $oldName) {
            mr_cache_del_prefix('lb_');
            mr_cache_del_prefix('track_top_');
        }
        mr_json_out(['ok' => true, 'user' => mr_user_payload($u, $bestTimes)]);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        mr_json_out(['ok' => false, 'message' => 'خطا در ذخیره پروفایل'], 500);
    }
}

if ($action === 'get_player_profile') {
    $player = mb_substr(trim((string)($_GET['player'] ?? '')), 0, 24);
    if ($player === '') {
        mr_json_out(['ok' => false, 'message' => 'نام بازیکن نامعتبر است'], 400);
    }

    $uStmt = $pdo->prepare("SELECT email, username, avatar_id, avatar_photo, selected_car, medals_json FROM mr_users WHERE username = ? LIMIT 1");
    $uStmt->execute([$player]);
    $u = $uStmt->fetch();

    $uEmail = $u ? strtolower(trim((string)$u['email'])) : null;
    $medalsArr = ($u && is_string($u['medals_json'] ?? null)) ? json_decode($u['medals_json'], true) : [];
    if (!is_array($medalsArr)) $medalsArr = [];
    $totalMedals = mr_sum_medals($medalsArr);
    $driverTier = mr_compute_driver_tier($totalMedals);

    $statsStmt = $pdo->prepare("
        SELECT
            COUNT(*) AS tracks_count,
            COALESCE(SUM(CASE WHEN rnk = 1 THEN 1 ELSE 0 END), 0) AS firsts,
            COALESCE(SUM(CASE WHEN rnk = 2 THEN 1 ELSE 0 END), 0) AS seconds,
            COALESCE(SUM(CASE WHEN rnk = 3 THEN 1 ELSE 0 END), 0) AS thirds
        FROM (
            SELECT s.track,
                   (SELECT COUNT(*) + 1 FROM mr_scores s2 WHERE s2.track = s.track AND s2.time_ms < s.time_ms) AS rnk
            FROM mr_scores s
            WHERE (? IS NOT NULL AND s.user_email = ?) OR s.player = ?
        ) t
    ");
    $statsStmt->execute([$uEmail, $uEmail, $player]);
    $stats = $statsStmt->fetch() ?: ['tracks_count' => 0, 'firsts' => 0, 'seconds' => 0, 'thirds' => 0];

    mr_json_out([
        'ok' => true,
        'profile' => [
            'player' => $u['username'] ?? $player,
            'driver_tier' => $driverTier,
            'total_medals' => $totalMedals,
            'tracks_count' => (int)$stats['tracks_count'],
            'firsts' => (int)$stats['firsts'],
            'seconds' => (int)$stats['seconds'],
            'thirds' => (int)$stats['thirds'],
            'selected_car' => $u['selected_car'] ?? null,
            'avatar_id' => $u['avatar_id'] ?? null,
            'avatar_photo' => $u['avatar_photo'] ?? null,
        ],
    ]);
}

function mr_fetch_track_tops(PDO $pdo, string $tracksParam, string $meParam): array {
    $trackList = $tracksParam !== '' ? array_values(array_unique(array_filter(array_map('mr_clean_track', explode(',', $tracksParam))))) : [];
    $trackList = array_slice($trackList, 0, 30);
    if (empty($trackList)) return [];

    $meKeys = [];
    if ($meParam !== '') {
        foreach (explode(',', $meParam) as $n) {
            $k = mb_strtolower(trim($n));
            if ($k !== '') $meKeys[$k] = true;
        }
    }

    // Batch-fetch current player's best time across all requested tracks in 1-2 indexed queries
    $myTimesByTrack = [];
    if (!empty($meKeys)) {
        $meList = array_slice(array_keys($meKeys), 0, 6);
        $mePh = implode(',', array_fill(0, count($meList), '?'));
        $tPh = implode(',', array_fill(0, count($trackList), '?'));

        $emailStmt = $pdo->prepare("SELECT DISTINCT email FROM mr_users WHERE username IN ($mePh) AND email != '' LIMIT 6");
        $emailStmt->execute($meList);
        $emails = $emailStmt->fetchAll(PDO::FETCH_COLUMN);

        if (!empty($emails)) {
            $emPh = implode(',', array_fill(0, count($emails), '?'));
            $meAllStmt = $pdo->prepare("
                SELECT track, MIN(time_ms) AS my_ms
                FROM mr_scores
                WHERE track IN ($tPh) AND (player IN ($mePh) OR user_email IN ($emPh))
                GROUP BY track
            ");
            $meAllStmt->execute(array_merge($trackList, $meList, $emails));
        } else {
            $meAllStmt = $pdo->prepare("
                SELECT track, MIN(time_ms) AS my_ms
                FROM mr_scores
                WHERE track IN ($tPh) AND player IN ($mePh)
                GROUP BY track
            ");
            $meAllStmt->execute(array_merge($trackList, $meList));
        }
        foreach ($meAllStmt->fetchAll() as $mr) {
            $tr = (string)($mr['track'] ?? '');
            $ms = (int)($mr['my_ms'] ?? 0);
            if ($tr !== '' && $ms > 0) $myTimesByTrack[$tr] = $ms;
        }
    }

    $topStmt = null;
    $rankStmt = null;
    $tops = [];

    $avatarAsUrl = (($_GET['avatar_mode'] ?? '') === 'url');
    $topCachePrefix = $avatarAsUrl ? 'track_top_u_' : 'track_top_';

    foreach ($trackList as $track) {
        $cachedTop = mr_cache_get($topCachePrefix . $track, 15);
        if ($cachedTop === null) {
            $topStmt ??= $pdo->prepare("
                SELECT s.player, s.time_ms, s.car, s.avatar_id, s.updated_at,
                       u.id AS u_id, u.username AS u_username, u.avatar_id AS u_avatar_id, u.avatar_photo AS u_avatar_photo
                FROM mr_scores s
                LEFT JOIN mr_users u ON u.email = s.user_email
                WHERE s.track = ?
                ORDER BY s.time_ms ASC
                LIMIT 1
            ");
            $topStmt->execute([$track]);
            $first = $topStmt->fetch();
            if ($first) {
                $avPhoto = $first['u_avatar_photo'] ?? null;
                if ($avatarAsUrl && is_string($avPhoto) && $avPhoto !== '') {
                    $avPhoto = mr_avatar_url(isset($first['u_id']) ? (int)$first['u_id'] : null, $avPhoto);
                }
                $cachedTop = [
                    'empty' => false,
                    'top' => [
                        'player' => $first['u_username'] ?? ($first['player'] ?? 'راننده'),
                        'time_ms' => (int)($first['time_ms'] ?? 0),
                        'car' => $first['car'] ?? 'crimson',
                        'avatar_id' => $first['u_avatar_id'] ?? ($first['avatar_id'] ?? null),
                        'avatar_photo' => $avPhoto,
                        'updated_at' => (int)($first['updated_at'] ?? 0),
                    ],
                ];
            } else {
                $cachedTop = ['empty' => true];
            }
            mr_cache_set($topCachePrefix . $track, $cachedTop);
        }

        if (!empty($cachedTop['empty']) || empty($cachedTop['top'])) continue;

        $myTimeMs = $myTimesByTrack[$track] ?? null;
        $myRank = null;
        if ($myTimeMs !== null) {
            $topMs = (int)($cachedTop['top']['time_ms'] ?? 0);
            if ($topMs > 0 && $myTimeMs <= $topMs) {
                $myRank = 1;
            } else {
                $rankStmt ??= $pdo->prepare("SELECT COUNT(*) + 1 FROM mr_scores WHERE track = ? AND time_ms < ?");
                $rankStmt->execute([$track, $myTimeMs]);
                $myRank = (int)$rankStmt->fetchColumn();
            }
        }

        $tops[$track] = [
            'top' => $cachedTop['top'],
            'my_rank' => $myRank,
            'my_time_ms' => $myTimeMs,
        ];
    }
    return $tops;
}

function mr_fetch_app_config_bundle(PDO $pdo): array {
    $cached = mr_cache_get('app_config_bundle', 15);
    if ($cached !== null && isset($cached['config']) && isset($cached['announcements'])) {
        return $cached;
    }
    $cfgRow = $pdo->query("SELECT min_version_code, latest_version_code, latest_version_name, update_url, update_message, telegram_channel, telegram_group, support_telegram, push_notice_json FROM mr_app_config WHERE id = 1 LIMIT 1")->fetch();
    $config = [
        'min_version_code' => (int)($cfgRow['min_version_code'] ?? 1),
        'latest_version_code' => (int)($cfgRow['latest_version_code'] ?? 1),
        'latest_version_name' => (string)($cfgRow['latest_version_name'] ?? '1.0.0'),
        'update_url' => (string)($cfgRow['update_url'] ?? 'https://arefazad.ir/mini-racer/'),
        'update_message' => (string)($cfgRow['update_message'] ?? 'نسخه جدید Apex Rush منتشر شد!'),
        'telegram_channel' => (string)($cfgRow['telegram_channel'] ?? ''),
        'telegram_group' => (string)($cfgRow['telegram_group'] ?? ''),
        'support_telegram' => (string)($cfgRow['support_telegram'] ?? 'https://t.me/Ho33einXD'),
    ];
    $pushNotice = null;
    $rawPush = trim((string)($cfgRow['push_notice_json'] ?? ''));
    if ($rawPush !== '') {
        $decodedPush = json_decode($rawPush, true);
        if (is_array($decodedPush) && trim((string)($decodedPush['title'] ?? '')) !== '' && trim((string)($decodedPush['body'] ?? '')) !== '') {
            $pushNotice = [
                'id' => (int)($decodedPush['id'] ?? 0),
                'title' => (string)$decodedPush['title'],
                'body' => (string)$decodedPush['body'],
                'ts' => (int)($decodedPush['ts'] ?? 0),
            ];
        }
    }
    $annStmt = $pdo->query("SELECT id, title, body, badge, is_pinned, UNIX_TIMESTAMP(created_at) AS ts FROM mr_announcements WHERE is_active = 1 ORDER BY is_pinned DESC, id DESC LIMIT 15");
    $announcements = [];
    foreach ($annStmt->fetchAll() as $a) {
        $announcements[] = [
            'id' => (int)$a['id'],
            'title' => (string)$a['title'],
            'body' => (string)$a['body'],
            'badge' => (string)$a['badge'],
            'is_pinned' => (bool)$a['is_pinned'],
            'ts' => (int)$a['ts'],
        ];
    }
    $bundle = ['config' => $config, 'announcements' => $announcements, 'push_notice' => $pushNotice];
    mr_cache_set('app_config_bundle', $bundle);
    return $bundle;
}

if ($action === 'get_track_tops') {
    $tops = mr_fetch_track_tops(
        $pdo,
        trim((string)($_GET['tracks'] ?? '')),
        trim((string)($_GET['me'] ?? ''))
    );
    mr_json_out([
        'ok' => true,
        'tops' => $tops,
    ]);
}

if ($action === 'get_leaderboard') {
    $track = mr_clean_track((string)($_GET['track'] ?? ''));
    $avatarAsUrl = (($_GET['avatar_mode'] ?? '') === 'url');
    $lbCacheKey = ($avatarAsUrl ? 'lb_u_' : 'lb_') . $track;
    $cachedLb = mr_cache_get($lbCacheKey, 10);
    if ($cachedLb !== null && !empty($cachedLb['ok'])) {
        mr_json_out($cachedLb);
    }

    $stmt = $pdo->prepare("
        SELECT s.player, s.time_ms, s.car, s.avatar_id, s.updated_at,
               u.id AS u_id, u.username AS u_username, u.avatar_id AS u_avatar_id, u.avatar_photo AS u_avatar_photo,
               COALESCE(u.is_premium, 0) AS is_premium
        FROM mr_scores s
        LEFT JOIN mr_users u ON u.email = s.user_email
        WHERE s.track = ?
        ORDER BY s.time_ms ASC
        LIMIT 100
    ");
    $stmt->execute([$track]);
    $rows = $stmt->fetchAll();

    $publicRows = [];
    foreach ($rows as $r) {
        $avPhoto = $r['u_avatar_photo'] ?? null;
        if ($avatarAsUrl && is_string($avPhoto) && $avPhoto !== '') {
            $avPhoto = mr_avatar_url(isset($r['u_id']) ? (int)$r['u_id'] : null, $avPhoto);
        }
        $publicRows[] = [
            'player' => $r['u_username'] ?? ($r['player'] ?? 'راننده'),
            'time_ms' => (int)$r['time_ms'],
            'car' => $r['car'] ?? 'crimson',
            'avatar_id' => $r['u_avatar_id'] ?? ($r['avatar_id'] ?? null),
            'avatar_photo' => $avPhoto,
            'updated_at' => (int)$r['updated_at'],
            'is_premium' => ((int)($r['is_premium'] ?? 0) === 1),
        ];
    }

    $topGhost = null;
    $gStmt = $pdo->prepare("
        SELECT s.player, s.time_ms, s.car, s.avatar_id, s.ghost_json,
               u.username AS u_username, u.avatar_id AS u_avatar_id
        FROM mr_scores s
        LEFT JOIN mr_users u ON u.email = s.user_email
        WHERE s.track = ?
        ORDER BY s.time_ms ASC
        LIMIT 1
    ");
    $gStmt->execute([$track]);
    $first = $gStmt->fetch();
    if ($first && !empty($first['ghost_json'])) {
        $frames = json_decode((string)$first['ghost_json'], true);
        if (is_array($frames) && !empty($frames)) {
            $topGhost = [
                'player' => $first['u_username'] ?? ($first['player'] ?? 'قهرمان'),
                'time_ms' => (int)$first['time_ms'],
                'car' => $first['car'] ?? 'crimson',
                'avatar_id' => $first['u_avatar_id'] ?? ($first['avatar_id'] ?? null),
                'frames' => $frames,
            ];
        }
    }

    $totalStmt = $pdo->prepare("SELECT COUNT(*) FROM mr_scores WHERE track = ?");
    $totalStmt->execute([$track]);
    $totalCount = (int)$totalStmt->fetchColumn();

    $lbPayload = [
        'ok' => true,
        'track' => $track,
        'total' => $totalCount,
        'entries' => $publicRows,
        'top_ghost' => $topGhost,
    ];
    mr_cache_set($lbCacheKey, $lbPayload);
    mr_json_out($lbPayload);
}

if ($action === 'submit_score') {
    if (!is_array($body)) {
        mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
    }

    $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
    $token = trim((string)($body['token'] ?? ''));
    if ($token === '') {
        mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
    }
    $uStmt = $pdo->prepare("SELECT * FROM mr_users WHERE token = ? LIMIT 1");
    $uStmt->execute([$token]);
    $userRow = $uStmt->fetch();
    $authUsername = $userRow ? mb_substr(trim((string)($userRow['username'] ?? '')), 0, 64, 'UTF-8') : '';
    if ($authUsername === '') {
        mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
    }
    mr_check_device_and_user_ban($pdo, $deviceHash, (int)$userRow['id']);

    if (empty($body)) {
        mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
    }

    $track = mr_clean_track((string)($body['track'] ?? ''));
    $player = $authUsername;
    $timeMs = (int)($body['time_ms'] ?? 0);
    $car = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['car'] ?? 'crimson')) ?: 'crimson';
    $avatarId = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['avatar_id'] ?? '')) ?: null;
    $aliases = is_array($body['aliases'] ?? null) ? $body['aliases'] : [];
    $ghost = $body['ghost'] ?? [];

    if ($timeMs < 3000 || $timeMs > 600000) {
        mr_json_out(['ok' => false, 'error' => 'Invalid race time'], 400);
    }

    if (mr_is_premium_car($car) && ((int)($userRow['is_premium'] ?? 0) !== 1)) {
        mr_json_out(['ok' => false, 'error' => 'premium_required', 'message' => 'این خودرو مخصوص حساب پریمیوم است.'], 403);
    }
    $userEmail = strtolower(trim((string)($userRow['email'] ?? '')));
    if ($userEmail === '') $userEmail = null;
    $player = $authUsername;
    $avatarId = (string)($userRow['avatar_id'] ?? $avatarId);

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
    if (count($cleanGhost) < 15) {
        mr_json_out(['ok' => false, 'error' => 'invalid_ghost', 'message' => 'داده مسابقه نامعتبر است.'], 400);
    }
    $lastGhostMs = (int)round(((float)$cleanGhost[count($cleanGhost) - 1][0]) * 1000.0);
    if ($lastGhostMs < 2000) {
        mr_json_out(['ok' => false, 'error' => 'ghost_mismatch', 'message' => 'زمان ثبت‌شده با مسیر مسابقه همخوانی ندارد.'], 400);
    }
    if (count($cleanGhost) < 1490 && abs($lastGhostMs - $timeMs) > 4500) {
        mr_json_out(['ok' => false, 'error' => 'ghost_mismatch', 'message' => 'زمان ثبت‌شده با مسیر مسابقه همخوانی ندارد.'], 400);
    }
    if (count($cleanGhost) >= 1490 && $lastGhostMs > ($timeMs + 2000)) {
        mr_json_out(['ok' => false, 'error' => 'ghost_mismatch', 'message' => 'زمان ثبت‌شده با مسیر مسابقه همخوانی ندارد.'], 400);
    }
    // Physics-based anti-cheat: verify actual driven distance, bounding box & realistic speed
    $totalDist = 0.0;
    $minX = (float)$cleanGhost[0][1]; $maxX = $minX;
    $minY = (float)$cleanGhost[0][2]; $maxY = $minY;
    for ($gi = 1; $gi < count($cleanGhost); $gi++) {
        $dt = (float)$cleanGhost[$gi][0] - (float)$cleanGhost[$gi - 1][0];
        if ($dt < 0) {
            mr_json_out(['ok' => false, 'error' => 'invalid_ghost_time', 'message' => 'ترتیب زمانی مسیر نامعتبر است.'], 400);
        }
        $gx = (float)$cleanGhost[$gi][1];
        $gy = (float)$cleanGhost[$gi][2];
        if ($gx < $minX) $minX = $gx; if ($gx > $maxX) $maxX = $gx;
        if ($gy < $minY) $minY = $gy; if ($gy > $maxY) $maxY = $gy;
        $dx = $gx - (float)$cleanGhost[$gi - 1][1];
        $dy = $gy - (float)$cleanGhost[$gi - 1][2];
        $segDist = hypot($dx, $dy);
        if ($dt > 0.05 && ($segDist / $dt) > 1400.0) {
            mr_json_out(['ok' => false, 'error' => 'speed_anomaly', 'message' => 'سرعت غیرطبیعی تشخیص داده شد.'], 400);
        }
        $totalDist += $segDist;
    }
    $avgSpeed = $totalDist / ($timeMs / 1000.0);
    if ($totalDist < 1500.0 || $avgSpeed > 950.0 || ($maxX - $minX) < 300.0 || ($maxY - $minY) < 300.0) {
        mr_json_out(['ok' => false, 'error' => 'physics_mismatch', 'message' => 'مسافت یا سرعت ثبت‌شده با فیزیک بازی همخوانی ندارد.'], 400);
    }
    $ghostJson = json_encode($cleanGhost, JSON_UNESCAPED_UNICODE);

    $pdo->beginTransaction();
    try {
        if (!empty($aliases)) {
            mr_merge_aliases_for_track($pdo, $track, $aliases, $player, $avatarId, $userEmail);
        }

        if ($userEmail !== null) {
            $find = $pdo->prepare("SELECT id, time_ms FROM mr_scores WHERE track = ? AND (user_email = ? OR player = ?) ORDER BY time_ms ASC LIMIT 1");
            $find->execute([$track, $userEmail, $player]);
        } else {
            $find = $pdo->prepare("SELECT id, time_ms FROM mr_scores WHERE track = ? AND player = ? ORDER BY time_ms ASC LIMIT 1");
            $find->execute([$track, $player]);
        }
        $existing = $find->fetch();

        $bestTimeMs = $timeMs;
        $now = time();
        $isNewOrImproved = false;
        if ($existing) {
            $existingMs = (int)$existing['time_ms'];
            if ($timeMs < $existingMs) {
                $isNewOrImproved = true;
                $pdo->prepare("UPDATE mr_scores SET player = ?, user_email = COALESCE(?, user_email), time_ms = ?, car = ?, avatar_id = COALESCE(?, avatar_id), ghost_json = ?, updated_at = ? WHERE id = ?")
                    ->execute([$player, $userEmail, $timeMs, $car, $avatarId, $ghostJson, $now, $existing['id']]);
            } else {
                $bestTimeMs = $existingMs;
                $pdo->prepare("UPDATE mr_scores SET player = ?, user_email = COALESCE(?, user_email), avatar_id = COALESCE(?, avatar_id) WHERE id = ?")
                    ->execute([$player, $userEmail, $avatarId, $existing['id']]);
            }
        } else {
            $isNewOrImproved = true;
            $pdo->prepare("INSERT INTO mr_scores (track, player, user_email, time_ms, car, avatar_id, ghost_json, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
                ->execute([$track, $player, $userEmail, $timeMs, $car, $avatarId, $ghostJson, $now]);
        }

        $roundRankStmt = $pdo->prepare("SELECT COUNT(*) + 1 FROM mr_scores WHERE track = ? AND time_ms < ?");
        $roundRankStmt->execute([$track, $timeMs]);
        $roundRank = (int)$roundRankStmt->fetchColumn();

        $isNewRecord = ($isNewOrImproved && $roundRank === 1);
        if ($isNewRecord) {
            $pdo->prepare("INSERT INTO mr_hangout_feed (player, kind, msg_code, meta) VALUES (?, 'record', 0, ?)")
                ->execute([$player, $track . '|' . $timeMs]);
            $pdo->exec("DELETE FROM mr_hangout_feed WHERE id NOT IN (SELECT id FROM (SELECT id FROM mr_hangout_feed ORDER BY id DESC LIMIT 80) AS t)");
        }

        if ($isNewOrImproved || $bestTimeMs === $timeMs) {
            $bestRank = $roundRank;
        } else {
            $rankStmt = $pdo->prepare("SELECT COUNT(*) + 1 FROM mr_scores WHERE track = ? AND time_ms < ?");
            $rankStmt->execute([$track, $bestTimeMs]);
            $bestRank = (int)$rankStmt->fetchColumn();
        }

        $totalStmt = $pdo->prepare("SELECT COUNT(*) FROM mr_scores WHERE track = ?");
        $totalStmt->execute([$track]);
        $total = (int)$totalStmt->fetchColumn();

        if ($isNewOrImproved && $userEmail !== null && $userRow) {
            $bestTimes = mr_fetch_best_times($pdo, $player, (string)$userEmail);
            $pdo->prepare("UPDATE mr_users SET best_times_json = ? WHERE id = ?")
                ->execute([json_encode(empty($bestTimes) ? new stdClass() : $bestTimes, JSON_UNESCAPED_UNICODE), $userRow['id']]);
        }

        $pdo->commit();
        mr_cache_del('lb_' . $track);
        mr_cache_del('lb_u_' . $track);
        mr_cache_del('track_top_' . $track);
        mr_cache_del('track_top_u_' . $track);
        if ($isNewRecord) {
            mr_cache_del('hangout_feed_0');
        }
        mr_json_out([
            'ok' => true,
            'rank' => $bestRank,
            'round_rank' => $roundRank,
            'total' => $total,
        ]);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        mr_json_out(['ok' => false, 'error' => 'db_submit_failed'], 500);
    }
}

if ($action === 'get_app_config') {
    try {
        $bundle = mr_fetch_app_config_bundle($pdo);
        mr_json_out(['ok' => true, 'config' => $bundle['config'], 'announcements' => $bundle['announcements'], 'push_notice' => $bundle['push_notice']]);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'get_bootstrap') {
    try {
        $bundle = mr_fetch_app_config_bundle($pdo);
        $tops = mr_fetch_track_tops(
            $pdo,
            trim((string)($_GET['tracks'] ?? '')),
            trim((string)($_GET['me'] ?? ''))
        );
        $isPremium = null;
        $authHdr = (string)($_SERVER['HTTP_AUTHORIZATION'] ?? '');
        $token = '';
        if (preg_match('/^\s*Bearer\s+(\S+)\s*$/i', $authHdr, $m)) {
            $token = trim($m[1]);
        }
        if ($token === '') {
            $token = trim((string)($_GET['token'] ?? ''));
        }
        if ($token !== '') {
            $pStmt = $pdo->prepare("SELECT is_premium FROM mr_users WHERE token = ? LIMIT 1");
            $pStmt->execute([$token]);
            $pRow = $pStmt->fetch();
            if ($pRow) {
                $isPremium = ((int)($pRow['is_premium'] ?? 0) === 1);
            }
        }
        mr_json_out([
            'ok' => true,
            'config' => $bundle['config'],
            'announcements' => $bundle['announcements'],
            'push_notice' => $bundle['push_notice'],
            'tops' => $tops,
            'is_premium' => $isPremium,
        ]);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'get_hangout') {
    try {
        $skipAvatars = ((string)($_GET['skip_avatars'] ?? '') === '1');
        $sinceId = max(0, (int)($_GET['since_id'] ?? 0));
        $needParam = trim((string)($_GET['need_avatars'] ?? ''));
        $needMap = [];
        if ($needParam !== '') {
            foreach (explode(',', $needParam) as $np) {
                $nk = strtolower(trim($np));
                if ($nk !== '') $needMap[$nk] = true;
            }
        }
        $fetchPhotos = !$skipAvatars || !empty($needMap);
        $useSince = ($sinceId > 0 && empty($needMap));
        $canUseCache = ($skipAvatars && empty($needMap) && $sinceId === 0);
        if ($canUseCache) {
            $cachedFeed = mr_cache_get('hangout_feed_0', 3);
            if ($cachedFeed !== null && !empty($cachedFeed['ok'])) {
                mr_json_out($cachedFeed);
            }
        }
        $whereSql = $useSince ? " WHERE mr_hangout_feed.id > ?" : "";
        $sql = "
            SELECT
                mr_hangout_feed.id,
                mr_hangout_feed.player,
                mr_hangout_feed.kind,
                mr_hangout_feed.msg_code,
                mr_hangout_feed.meta,
                mr_hangout_feed.message,
                mr_hangout_feed.reply_to,
                mr_hangout_feed.reply_to_id,
                mr_hangout_feed.reply_snippet,
                (mr_hangout_feed.edited_at IS NOT NULL) AS is_edited,
                UNIX_TIMESTAMP(mr_hangout_feed.created_at) AS ts,
                COALESCE(mr_users.driver_tier, 'راننده پیست') AS driver_tier,
                COALESCE(mr_users.avatar_id, 'helmet') AS avatar_id,
                COALESCE(mr_users.is_premium, 0) AS is_premium,
                IF(mr_users.avatar_photo IS NOT NULL AND mr_users.avatar_photo != '', LEFT(MD5(mr_users.avatar_photo), 8), '') AS avatar_hash" . ($fetchPhotos ? ",
                mr_users.avatar_photo" : "") . "
            FROM mr_hangout_feed
            LEFT JOIN mr_users ON (mr_hangout_feed.user_id IS NOT NULL AND mr_users.id = mr_hangout_feed.user_id) OR (mr_hangout_feed.user_id IS NULL AND mr_users.username = mr_hangout_feed.player)
            $whereSql
            ORDER BY mr_hangout_feed.id DESC
            LIMIT 50
        ";
        if ($useSince) {
            $stmt = $pdo->prepare($sql);
            $stmt->execute([$sinceId]);
        } else {
            $stmt = $pdo->query($sql);
        }
        $rows = $stmt->fetchAll();
        $items = [];
        $avatars = [];
        $avatarHashes = [];
        foreach ($rows as $r) {
            $pKey = strtolower(trim((string)$r['player']));
            $aHash = (string)($r['avatar_hash'] ?? '');
            if ($pKey !== '' && $aHash !== '' && !isset($avatarHashes[$pKey])) {
                $avatarHashes[$pKey] = $aHash;
            }
            if ($fetchPhotos && $pKey !== '' && !isset($avatars[$pKey])) {
                $shouldInclude = empty($needMap) || isset($needMap[$pKey]);
                if ($shouldInclude && is_string($r['avatar_photo'] ?? null) && trim($r['avatar_photo']) !== '') {
                    $avatars[$pKey] = $r['avatar_photo'];
                }
            }
            $items[] = [
                'id' => (int)$r['id'],
                'player' => (string)$r['player'],
                'kind' => (string)$r['kind'],
                'msg_code' => (int)$r['msg_code'],
                'meta' => $r['meta'] !== null ? (string)$r['meta'] : null,
                'message' => $r['message'] !== null ? (string)$r['message'] : null,
                'reply_to' => $r['reply_to'] !== null ? (string)$r['reply_to'] : null,
                'reply_to_id' => $r['reply_to_id'] !== null ? (int)$r['reply_to_id'] : null,
                'reply_snippet' => $r['reply_snippet'] !== null ? (string)$r['reply_snippet'] : null,
                'is_edited' => (bool)$r['is_edited'],
                'ts' => (int)$r['ts'],
                'driver_tier' => (string)$r['driver_tier'],
                'avatar_id' => (string)$r['avatar_id'],
                'is_premium' => ((int)($r['is_premium'] ?? 0) === 1),
            ];
        }
        $feedPayload = ['ok' => true, 'items' => $items, 'avatars' => (object)$avatars, 'avatar_hashes' => (object)$avatarHashes];
        if ($canUseCache) {
            mr_cache_set('hangout_feed_0', $feedPayload);
        }
        mr_json_out($feedPayload);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'post_hangout') {
    try {
        if (!is_array($body)) {
            mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
        }
        $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
        $token = trim((string)($body['token'] ?? ''));
        if ($token === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        $uStmt = $pdo->prepare("SELECT id, username, is_premium FROM mr_users WHERE token = ? LIMIT 1");
        $uStmt->execute([$token]);
        $authUser = $uStmt->fetch();
        $authUsername = $authUser ? mb_substr(trim((string)($authUser['username'] ?? '')), 0, 64, 'UTF-8') : '';
        if ($authUsername === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        mr_check_device_and_user_ban($pdo, $deviceHash, (int)$authUser['id']);
        $player = $authUsername;
        $msgCode = (int)($body['msg_code'] ?? 0);
        if ($msgCode < 0 || $msgCode > 255) {
            $msgCode = 0;
        }
        $rawMsg = trim((string)($body['message'] ?? ''));
        $rawMsg = preg_replace('/[\r\n\t]+/u', ' ', $rawMsg) ?? $rawMsg;
        $message = mb_substr(trim($rawMsg), 0, 160, 'UTF-8');
        $rawReply = trim((string)($body['reply_to'] ?? ''));
        $replyTo = $rawReply !== '' ? mb_substr($rawReply, 0, 64, 'UTF-8') : null;
        $rawReplyId = (int)($body['reply_to_id'] ?? 0);
        $replyToId = $rawReplyId > 0 ? $rawReplyId : null;
        $rawSnippet = trim((string)($body['reply_snippet'] ?? ''));
        $rawSnippet = preg_replace('/[\r\n\t]+/u', ' ', $rawSnippet) ?? $rawSnippet;
        $cleanSnippet = mb_substr(trim($rawSnippet), 0, 90, 'UTF-8');
        $replySnippet = $cleanSnippet !== '' ? $cleanSnippet : null;
        if ($message === '' && ($msgCode < 1 || $msgCode > 12)) {
            mr_json_out(['ok' => false, 'error' => 'Invalid input'], 400);
        }
        $cooldownSecs = ((int)($authUser['is_premium'] ?? 0) === 1) ? 2 : 5;
        $coolStmt = $pdo->prepare("
            SELECT 1
            FROM mr_hangout_feed
            WHERE (user_id = ? OR (user_id IS NULL AND LOWER(player) = LOWER(?))) AND kind = 'chat' AND TIMESTAMPDIFF(SECOND, created_at, NOW()) < ?
            ORDER BY id DESC
            LIMIT 1
        ");
        $coolStmt->execute([(int)$authUser['id'], $player, $cooldownSecs]);
        if ($coolStmt->fetch()) {
            mr_json_out(['ok' => false, 'error' => 'cooldown']);
        }
        $ins = $pdo->prepare("INSERT INTO mr_hangout_feed (user_id, player, kind, msg_code, message, reply_to, reply_to_id, reply_snippet) VALUES (?, ?, 'chat', ?, ?, ?, ?, ?)");
        $ins->execute([(int)$authUser['id'], $player, $msgCode, $message !== '' ? $message : null, $replyTo, $replyToId, $replySnippet]);
        $pdo->exec("DELETE FROM mr_hangout_feed WHERE id NOT IN (SELECT id FROM (SELECT id FROM mr_hangout_feed ORDER BY id DESC LIMIT 80) AS t)");
        mr_cache_del('hangout_feed_0');
        mr_json_out(['ok' => true]);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'edit_hangout') {
    try {
        if (!is_array($body)) {
            mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
        }
        $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
        $token = trim((string)($body['token'] ?? ''));
        if ($token === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        $uStmt = $pdo->prepare("SELECT id, username, is_premium FROM mr_users WHERE token = ? LIMIT 1");
        $uStmt->execute([$token]);
        $authUser = $uStmt->fetch();
        $authUsername = $authUser ? mb_substr(trim((string)($authUser['username'] ?? '')), 0, 64, 'UTF-8') : '';
        if ($authUsername === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        mr_check_device_and_user_ban($pdo, $deviceHash, (int)$authUser['id']);
        $id = (int)($body['id'] ?? 0);
        $player = $authUsername;
        $rawMsg = trim((string)($body['message'] ?? ''));
        $rawMsg = preg_replace('/[\r\n\t]+/u', ' ', $rawMsg) ?? $rawMsg;
        $message = mb_substr(trim($rawMsg), 0, 160, 'UTF-8');
        if ($id <= 0 || $message === '') {
            mr_json_out(['ok' => false, 'error' => 'Invalid input'], 400);
        }
        $upd = $pdo->prepare("UPDATE mr_hangout_feed SET message = ?, msg_code = 0, edited_at = NOW() WHERE id = ? AND (user_id = ? OR (user_id IS NULL AND LOWER(player) = LOWER(?))) AND kind = 'chat'");
        $upd->execute([$message, $id, (int)$authUser['id'], $player]);
        if ($upd->rowCount() > 0) {
            mr_cache_del('hangout_feed_0');
            mr_json_out(['ok' => true]);
        }
        mr_json_out(['ok' => false, 'error' => 'not_found']);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'delete_hangout') {
    try {
        if (!is_array($body)) {
            mr_json_out(['ok' => false, 'error' => 'Invalid JSON payload'], 400);
        }
        $deviceHash = mr_clean_device_hash((string)($body['device_hash'] ?? ''));
        $token = trim((string)($body['token'] ?? ''));
        if ($token === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        $uStmt = $pdo->prepare("SELECT id, username, is_premium FROM mr_users WHERE token = ? LIMIT 1");
        $uStmt->execute([$token]);
        $authUser = $uStmt->fetch();
        $authUsername = $authUser ? mb_substr(trim((string)($authUser['username'] ?? '')), 0, 64, 'UTF-8') : '';
        if ($authUsername === '') {
            mr_json_out(['ok' => false, 'error' => 'unauthorized'], 401);
        }
        mr_check_device_and_user_ban($pdo, $deviceHash, (int)$authUser['id']);
        $id = (int)($body['id'] ?? 0);
        $player = $authUsername;
        if ($id <= 0) {
            mr_json_out(['ok' => false, 'error' => 'Invalid input'], 400);
        }
        $del = $pdo->prepare("DELETE FROM mr_hangout_feed WHERE id = ? AND (user_id = ? OR (user_id IS NULL AND LOWER(player) = LOWER(?))) AND kind = 'chat'");
        $del->execute([$id, (int)$authUser['id'], $player]);
        if ($del->rowCount() > 0) {
            mr_cache_del('hangout_feed_0');
            mr_json_out(['ok' => true]);
        }
        mr_json_out(['ok' => false, 'error' => 'not_found']);
    } catch (Throwable $e) {
        mr_json_out(['ok' => false, 'error' => 'server_error'], 500);
    }
}

if ($action === 'record_purchase') {
    if (!is_array($body)) {
        mr_json_out(['ok' => false, 'message' => 'درخواست نامعتبر'], 400);
    }
    $token = trim((string)($body['token'] ?? ''));
    $sku = preg_replace('/[^a-zA-Z0-9_\-]/', '', (string)($body['sku'] ?? ''));
    $pToken = trim((string)($body['purchase_token'] ?? ''));
    $orderId = trim((string)($body['order_id'] ?? '')) ?: null;
    $sig = trim((string)($body['data_signature'] ?? ''));
    $origJson = trim((string)($body['original_json'] ?? ''));
    if ($token === '' || ($sku !== 'premium_pass' && $sku !== 'vip_pass') || $pToken === '') {
        mr_json_out(['ok' => false, 'message' => 'اطلاعات خرید ناقص یا نامعتبر است.'], 400);
    }
    if (!mr_verify_bazaar_signature($origJson, $sig, $sku, $pToken)) {
        mr_json_out(['ok' => false, 'error' => 'invalid_signature', 'message' => 'تأیید امضای دیجیتال کافه‌بازار ناموفق بود.'], 403);
    }
    $uStmt = $pdo->prepare("SELECT * FROM mr_users WHERE token = ? LIMIT 1");
    $uStmt->execute([$token]);
    $u = $uStmt->fetch();
    if (!$u) {
        mr_json_out(['ok' => false, 'error' => 'unauthorized', 'message' => 'لطفاً ابتدا وارد حساب کاربری شوید.'], 401);
    }
    $ownerStmt = $pdo->prepare("SELECT user_id FROM mr_purchases WHERE purchase_token = ? LIMIT 1");
    $ownerStmt->execute([mb_substr($pToken, 0, 250)]);
    $existingOwner = $ownerStmt->fetch();
    if ($existingOwner && (int)$existingOwner['user_id'] !== (int)$u['id']) {
        mr_json_out(['ok' => false, 'error' => 'receipt_in_use', 'message' => 'این رسید خرید قبلاً روی یک حساب کاربری دیگر ثبت شده است.'], 409);
    }
    $ins = $pdo->prepare("
        INSERT INTO mr_purchases (user_id, username, sku, purchase_token, order_id, data_signature)
        VALUES (?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE purchase_token = VALUES(purchase_token), order_id = VALUES(order_id), data_signature = VALUES(data_signature)
    ");
    $ins->execute([(int)$u['id'], (string)$u['username'], $sku, mb_substr($pToken, 0, 250), $orderId, $sig]);
    $pdo->prepare("UPDATE mr_users SET is_premium = 1 WHERE id = ?")->execute([(int)$u['id']]);
    $u['is_premium'] = 1;
    mr_json_out(['ok' => true, 'message' => 'حساب پریمیوم با موفقیت فعال شد!', 'user' => mr_user_payload($u)]);
}

if ($action === 'admin_delete_hangout') {
    mr_require_admin($pdo, is_array($body) ? $body : []);
    $id = (int)($body['id'] ?? 0);
    if ($id <= 0) mr_json_out(['ok' => false, 'message' => 'شناسه پیام نامعتبر است'], 400);
    $stmt = $pdo->prepare("DELETE FROM mr_hangout_feed WHERE id = ?");
    $stmt->execute([$id]);
    mr_cache_del('hangout_feed_0');
    mr_json_out(['ok' => true, 'message' => 'پیام با موفقیت حذف شد.']);
}

if ($action === 'admin_ban_user') {
    mr_require_admin($pdo, is_array($body) ? $body : []);
    $target = trim((string)($body['target_player'] ?? ''));
    $hours = max(0, (int)($body['duration_hours'] ?? 24));
    $reason = trim((string)($body['reason'] ?? 'نقض قوانین')) ?: 'نقض قوانین';
    if ($target === '') mr_json_out(['ok' => false, 'message' => 'نام راننده مشخص نیست'], 400);
    $uStmt = $pdo->prepare("SELECT id, email, username FROM mr_users WHERE LOWER(username) = LOWER(?) LIMIT 1");
    $uStmt->execute([$target]);
    $uRow = $uStmt->fetch();
    if (!$uRow) mr_json_out(['ok' => false, 'message' => 'کاربر در دیتابیس پیدا نشد'], 404);
    if (mr_is_admin_user($uRow)) mr_json_out(['ok' => false, 'message' => 'امکان مسدود کردن ادمین وجود ندارد'], 400);
    $banUntil = $hours > 0 ? (time() + ($hours * 3600)) : 0;
    $pdo->prepare("UPDATE mr_users SET is_banned = 1, ban_until = ?, ban_reason = ? WHERE id = ?")
        ->execute([$banUntil, mb_substr($reason, 0, 250, 'UTF-8'), $uRow['id']]);
    $msg = $hours > 0 ? "{$uRow['username']} به مدت {$hours} ساعت از چت محروم شد." : "{$uRow['username']} به صورت دائمی از چت محروم شد.";
    mr_json_out(['ok' => true, 'message' => $msg]);
}

if ($action === 'admin_ban_device') {
    mr_require_admin($pdo, is_array($body) ? $body : []);
    $target = trim((string)($body['target_player'] ?? ''));
    $hours = max(0, (int)($body['duration_hours'] ?? 24));
    $reason = trim((string)($body['reason'] ?? 'نقض قوانین')) ?: 'نقض قوانین';
    if ($target === '') mr_json_out(['ok' => false, 'message' => 'نام راننده مشخص نیست'], 400);
    $uStmt = $pdo->prepare("SELECT id, email, username, device_hash FROM mr_users WHERE LOWER(username) = LOWER(?) LIMIT 1");
    $uStmt->execute([$target]);
    $uRow = $uStmt->fetch();
    if (!$uRow) mr_json_out(['ok' => false, 'message' => 'کاربر پیدا نشد'], 404);
    if (mr_is_admin_user($uRow)) mr_json_out(['ok' => false, 'message' => 'امکان بن دستگاه ادمین وجود ندارد'], 400);
    $hash = strtolower(trim((string)($uRow['device_hash'] ?? '')));
    if ($hash === '') {
        mr_json_out(['ok' => false, 'message' => 'شناسه دستگاه این کاربر هنوز ثبت نشده؛ می‌توانید اکانتش را محروم کنید.'], 400);
    }
    $banUntil = $hours > 0 ? (time() + ($hours * 3600)) : 0;
    $pdo->prepare("
        INSERT INTO mr_banned_devices (device_hash, reason, banned_player, ban_until)
        VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE reason = VALUES(reason), banned_player = VALUES(banned_player), ban_until = VALUES(ban_until)
    ")->execute([$hash, mb_substr($reason, 0, 250, 'UTF-8'), $uRow['username'], $banUntil]);
    $pdo->prepare("UPDATE mr_users SET is_banned = 1, ban_until = ?, ban_reason = ? WHERE id = ?")
        ->execute([$banUntil, mb_substr($reason, 0, 250, 'UTF-8'), $uRow['id']]);
    $msg = $hours > 0 ? "دستگاهِ {$uRow['username']} به مدت {$hours} ساعت بن شد." : "دستگاهِ {$uRow['username']} به صورت دائمی بن شد.";
    mr_json_out(['ok' => true, 'message' => $msg]);
}

if ($action === 'admin_unban_user') {
    mr_require_admin($pdo, is_array($body) ? $body : []);
    $target = trim((string)($body['target_player'] ?? ''));
    if ($target === '') mr_json_out(['ok' => false, 'message' => 'نام راننده مشخص نیست'], 400);
    $uStmt = $pdo->prepare("SELECT id, username, device_hash FROM mr_users WHERE LOWER(username) = LOWER(?) LIMIT 1");
    $uStmt->execute([$target]);
    $uRow = $uStmt->fetch();
    if (!$uRow) mr_json_out(['ok' => false, 'message' => 'کاربر پیدا نشد'], 404);
    $pdo->prepare("UPDATE mr_users SET is_banned = 0, ban_until = 0, ban_reason = NULL WHERE id = ?")->execute([$uRow['id']]);
    if (!empty($uRow['device_hash'])) {
        $pdo->prepare("DELETE FROM mr_banned_devices WHERE device_hash = ?")->execute([$uRow['device_hash']]);
    }
    mr_json_out(['ok' => true, 'message' => "محرومیت اکانت و دستگاهِ {$uRow['username']} برداشته شد."]);
}

mr_json_out(['ok' => false, 'error' => 'Unsupported action'], 400);
