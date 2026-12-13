
-- ================================================================
-- VCT Analytics — сховище даних, схема «Зірка» (MySQL 8.0.16+)
-- Центральна таблиця: fact_player_map_performance
-- Гранулярність: 1 рядок = 1 гравець у 1 матчі на 1 карті.
-- ================================================================

-- 1. Створення бази даних
CREATE DATABASE IF NOT EXISTS dw
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE dw;

-- Дозволяємо явно вставляти 0 в AUTO_INCREMENT
SET SESSION sql_mode =
    IF(
        FIND_IN_SET('NO_AUTO_VALUE_ON_ZERO', @@SESSION.sql_mode) > 0,
        @@SESSION.sql_mode,
        CONCAT_WS(',', @@SESSION.sql_mode, 'NO_AUTO_VALUE_ON_ZERO')
    );

-- ================================================================
-- 2. ВИМІР ДАТИ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_date (
    date_key       INT PRIMARY KEY,
    full_date      DATE NOT NULL UNIQUE,
    day_of_month   SMALLINT NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
    month_num      SMALLINT NOT NULL CHECK (month_num BETWEEN 1 AND 12),
    month_name     VARCHAR(20) NOT NULL,
    quarter_num    SMALLINT NOT NULL CHECK (quarter_num BETWEEN 1 AND 4),
    year_num       SMALLINT NOT NULL,
    week_num       SMALLINT,
    day_of_week    SMALLINT,
    is_weekend     BOOLEAN NOT NULL DEFAULT FALSE
) ENGINE=InnoDB;

-- ================================================================
-- 3. ВИМІР ТУРНІРУ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_tournament (
    tournament_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    source_tournament_id VARCHAR(100),
    tournament_name VARCHAR(200) NOT NULL,
    season_year     SMALLINT,
    region          VARCHAR(80),
    stage           VARCHAR(120),
    tournament_tier VARCHAR(50),

    CONSTRAINT uq_dim_tournament_natural
        UNIQUE (source_tournament_id, tournament_name, stage)
) ENGINE=InnoDB;

-- ================================================================
-- 4. ВИМІР МАТЧУ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_match (
    match_key       BIGINT AUTO_INCREMENT PRIMARY KEY,
    source_match_id VARCHAR(120) NOT NULL UNIQUE,
    match_name      VARCHAR(250),
    match_format    VARCHAR(30),
    match_status    VARCHAR(40),
    match_url       TEXT
) ENGINE=InnoDB;

-- ================================================================
-- 5. ВИМІР КОМАНДИ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_team (
    team_key        BIGINT AUTO_INCREMENT PRIMARY KEY,
    source_team_id  VARCHAR(100),
    team_name       VARCHAR(160) NOT NULL,
    region          VARCHAR(80),
    country         VARCHAR(80),

    CONSTRAINT uq_dim_team_natural
        UNIQUE (source_team_id, team_name)
) ENGINE=InnoDB;

-- ================================================================
-- 6. ВИМІР ГРАВЦЯ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_player (
    player_key       BIGINT AUTO_INCREMENT PRIMARY KEY,
    source_player_id VARCHAR(100),
    player_nickname  VARCHAR(120) NOT NULL,
    real_name        VARCHAR(160),
    country          VARCHAR(80),

    CONSTRAINT uq_dim_player_natural
        UNIQUE (source_player_id, player_nickname)
) ENGINE=InnoDB;

-- ================================================================
-- 7. ВИМІР АГЕНТА
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_agent (
    agent_key       BIGINT AUTO_INCREMENT PRIMARY KEY,
    agent_name      VARCHAR(100) NOT NULL UNIQUE,
    agent_role      VARCHAR(40)
) ENGINE=InnoDB;

-- ================================================================
-- 8. ВИМІР ІГРОВОЇ КАРТИ
-- ================================================================

CREATE TABLE IF NOT EXISTS dim_map (
    map_key         BIGINT AUTO_INCREMENT PRIMARY KEY,
    map_name        VARCHAR(100) NOT NULL UNIQUE,
    map_pool_status VARCHAR(40)
) ENGINE=InnoDB;

-- ================================================================
-- 9. СЛУЖБОВІ ЗАПИСИ «НЕВІДОМО»
-- ================================================================

INSERT IGNORE INTO dim_date (
    date_key, full_date, day_of_month, month_num, month_name,
    quarter_num, year_num, week_num, day_of_week, is_weekend
)
VALUES (
    0, '1900-01-01', 1, 1, 'Unknown',
    1, 1900, NULL, NULL, FALSE
);

INSERT IGNORE INTO dim_tournament (
    tournament_key, source_tournament_id, tournament_name,
    season_year, region, stage, tournament_tier
)
VALUES (0, 'UNKNOWN', 'Невідомий турнір', NULL, NULL, NULL, NULL);

INSERT IGNORE INTO dim_match (
    match_key, source_match_id, match_name,
    match_format, match_status, match_url
)
VALUES (0, 'UNKNOWN', 'Невідомий матч', NULL, NULL, NULL);

INSERT IGNORE INTO dim_team (
    team_key, source_team_id, team_name, region, country
)
VALUES (0, 'UNKNOWN', 'Невідома команда', NULL, NULL);

INSERT IGNORE INTO dim_player (
    player_key, source_player_id, player_nickname, real_name, country
)
VALUES (0, 'UNKNOWN', 'Невідомий гравець', NULL, NULL);

INSERT IGNORE INTO dim_agent (
    agent_key, agent_name, agent_role
)
VALUES (0, 'Unknown agent', NULL);

INSERT IGNORE INTO dim_map (
    map_key, map_name, map_pool_status
)
VALUES (0, 'Unknown map', NULL);

-- ================================================================
-- 10. ЦЕНТРАЛЬНА ТАБЛИЦЯ ФАКТІВ
-- ================================================================

CREATE TABLE IF NOT EXISTS fact_player_map_performance (
    performance_key BIGINT AUTO_INCREMENT PRIMARY KEY,

    -- Зовнішні ключі до вимірів
    date_key        INT NOT NULL,
    tournament_key  BIGINT NOT NULL,
    match_key       BIGINT NOT NULL,
    team_key        BIGINT NOT NULL,
    player_key      BIGINT NOT NULL,
    agent_key       BIGINT NOT NULL,
    map_key         BIGINT NOT NULL,

    -- Ідентифікатор вихідного рядка
    source_row_id   VARCHAR(160),

    -- Адитивні міри
    kills           INT CHECK (kills IS NULL OR kills >= 0),
    deaths          INT CHECK (deaths IS NULL OR deaths >= 0),
    assists         INT CHECK (assists IS NULL OR assists >= 0),
    first_kills     INT CHECK (first_kills IS NULL OR first_kills >= 0),
    first_deaths    INT CHECK (first_deaths IS NULL OR first_deaths >= 0),
    rounds_played   INT CHECK (rounds_played IS NULL OR rounds_played >= 0),

    -- Неадитивні / напівадитивні міри
    average_combat_score DECIMAL(8,2)
        CHECK (average_combat_score IS NULL OR average_combat_score >= 0),

    kd_ratio        DECIMAL(8,3),

    headshot_pct    DECIMAL(5,2)
        CHECK (headshot_pct IS NULL OR headshot_pct BETWEEN 0 AND 100),

    kast_pct        DECIMAL(5,2)
        CHECK (kast_pct IS NULL OR kast_pct BETWEEN 0 AND 100),

    loaded_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    -- Гранулярність: гравець × матч × карта
    CONSTRAINT uq_fact_player_match_map
        UNIQUE (match_key, player_key, map_key),

    -- Зовнішні ключі
    CONSTRAINT fk_fact_date
        FOREIGN KEY (date_key) REFERENCES dim_date(date_key),

    CONSTRAINT fk_fact_tournament
        FOREIGN KEY (tournament_key) REFERENCES dim_tournament(tournament_key),

    CONSTRAINT fk_fact_match
        FOREIGN KEY (match_key) REFERENCES dim_match(match_key),

    CONSTRAINT fk_fact_team
        FOREIGN KEY (team_key) REFERENCES dim_team(team_key),

    CONSTRAINT fk_fact_player
        FOREIGN KEY (player_key) REFERENCES dim_player(player_key),

    CONSTRAINT fk_fact_agent
        FOREIGN KEY (agent_key) REFERENCES dim_agent(agent_key),

    CONSTRAINT fk_fact_map
        FOREIGN KEY (map_key) REFERENCES dim_map(map_key)

) ENGINE=InnoDB
COMMENT='Фактова таблиця. Один гравець на одній карті одного матчу.';

-- ================================================================
-- 11. ІНДЕКСИ ДЛЯ АНАЛІТИКИ
-- ================================================================

CREATE INDEX ix_fact_date
    ON fact_player_map_performance(date_key);

CREATE INDEX ix_fact_player_date
    ON fact_player_map_performance(player_key, date_key);

CREATE INDEX ix_fact_team_date
    ON fact_player_map_performance(team_key, date_key);

CREATE INDEX ix_fact_agent_map
    ON fact_player_map_performance(agent_key, map_key);

CREATE INDEX ix_fact_tournament
    ON fact_player_map_performance(tournament_key);

-- ================================================================
-- 12. КОМЕНТАРІ ДО МІР
-- ================================================================

ALTER TABLE fact_player_map_performance
    MODIFY kills INT
        COMMENT 'Адитивна міра: кількість убивств.',
    MODIFY deaths INT
        COMMENT 'Адитивна міра: кількість смертей.',
    MODIFY assists INT
        COMMENT 'Адитивна міра: кількість асистів.',
    MODIFY average_combat_score DECIMAL(8,2)
        COMMENT 'Усереднювана міра ACS: використовувати AVG, не SUM.',
    MODIFY kd_ratio DECIMAL(8,3)
        COMMENT 'Неадитивна міра K/D: SUM(kills)/NULLIF(SUM(deaths),0).',
    MODIFY headshot_pct DECIMAL(5,2)
        COMMENT 'Неадитивна міра: відсоток влучань у голову.',
    MODIFY kast_pct DECIMAL(5,2)
        COMMENT 'Неадитивна міра: відсоток KAST.';

-- ================================================================
-- 13. ПЕРЕВІРКА СТВОРЕНИХ ТАБЛИЦЬ
-- ================================================================

SHOW TABLES;

-- Перевірка структури центральної таблиці
DESCRIBE fact_player_map_performance;

-- Перевірка службових записів
SELECT * FROM dim_date WHERE date_key = 0;
SELECT * FROM dim_tournament WHERE tournament_key = 0;
SELECT * FROM dim_match WHERE match_key = 0;
SELECT * FROM dim_team WHERE team_key = 0;
SELECT * FROM dim_player WHERE player_key = 0;
SELECT * FROM dim_agent WHERE agent_key = 0;
SELECT * FROM dim_map WHERE map_key = 0;