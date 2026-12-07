-- Mini Racer MySQL Schema
CREATE TABLE IF NOT EXISTS mr_users (
  id INT AUTO_INCREMENT PRIMARY KEY,
  email VARCHAR(190) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  username VARCHAR(64) NOT NULL,
  avatar_id VARCHAR(32) NOT NULL DEFAULT 'helmet',
  selected_car VARCHAR(32) NOT NULL DEFAULT 'f1_crimson',
  selected_trail VARCHAR(32) NOT NULL DEFAULT 'smoke',
  medals_json TEXT NULL,
  auth_token VARCHAR(128) NULL INDEX,
  reset_code VARCHAR(12) NULL,
  reset_expires DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS mr_records (
  id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NULL,
  track_id VARCHAR(64) NOT NULL,
  player_name VARCHAR(64) NOT NULL,
  avatar_id VARCHAR(32) NOT NULL DEFAULT 'helmet',
  car_id VARCHAR(32) NOT NULL DEFAULT 'f1_crimson',
  time_ms INT NOT NULL,
  ghost_json LONGTEXT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uq_track_player (track_id, player_name),
  INDEX idx_track_time (track_id, time_ms),
  CONSTRAINT fk_records_user FOREIGN KEY (user_id) REFERENCES mr_users(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
