-- Gryzzly SaaS Analytics | 01: schema, load, cleaning  (MySQL 8.0)
-- Run from the folder that holds the CSV files:
--   mysql --local-infile=1 -u root -p < 01_setup_and_load.sql
-- If LOCAL INFILE is refused, first run:  SET GLOBAL local_infile = 1;
DROP DATABASE IF EXISTS gryzzly;
CREATE DATABASE gryzzly;
USE gryzzly;

CREATE TABLE teams (id CHAR(36) PRIMARY KEY, created_at DATETIME NOT NULL, deleted_at DATETIME NULL);
CREATE TABLE users (id CHAR(36) PRIMARY KEY, created_at DATETIME NOT NULL, deleted_at DATETIME NULL,
  team_id CHAR(36) NOT NULL, KEY(team_id));
CREATE TABLE subscriptions (team_id CHAR(36) PRIMARY KEY, subscribe_at DATETIME NULL, disabled_at DATETIME NULL,
  status VARCHAR(20), offer VARCHAR(20), trial_start_at DATETIME, trial_end_at DATETIME);
CREATE TABLE projects (id CHAR(36) PRIMARY KEY, created_at DATETIME, team_id CHAR(36), KEY(team_id));
CREATE TABLE tasks (id CHAR(36) PRIMARY KEY, created_at DATETIME, is_container TINYINT,
  parent_id CHAR(36) NULL, project_id CHAR(36), KEY(project_id));
CREATE TABLE stg_projects_computed (id CHAR(36) PRIMARY KEY, planned VARCHAR(30), elapsed VARCHAR(30));
CREATE TABLE stg_tasks_computed (id CHAR(36) PRIMARY KEY, planned VARCHAR(30), elapsed VARCHAR(30));
CREATE TABLE declarations (id CHAR(36), created_at DATETIME, work_date DATE, duration_ns BIGINT,
  source VARCHAR(10), user_id CHAR(36), task_id CHAR(36));

-- Timestamps are all UTC (+00); LEFT(..,19) keeps 'YYYY-MM-DD HH:MM:SS'.
LOAD DATA LOCAL INFILE 'teams.csv' INTO TABLE teams FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,@d) SET created_at=LEFT(@c,19), deleted_at=NULLIF(LEFT(@d,19),'');
LOAD DATA LOCAL INFILE 'users.csv' INTO TABLE users FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,@d,team_id) SET created_at=LEFT(@c,19), deleted_at=NULLIF(LEFT(@d,19),'');
LOAD DATA LOCAL INFILE 'subscriptions.csv' INTO TABLE subscriptions FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (team_id,@s,@d,status,offer,@a,@b) SET subscribe_at=NULLIF(LEFT(@s,19),''), disabled_at=NULLIF(LEFT(@d,19),''),
 trial_start_at=LEFT(@a,19), trial_end_at=LEFT(@b,19);
LOAD DATA LOCAL INFILE 'projects.csv' INTO TABLE projects FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,team_id) SET created_at=LEFT(@c,19);
LOAD DATA LOCAL INFILE 'tasks.csv' INTO TABLE tasks FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,@k,@p,project_id) SET created_at=LEFT(@c,19), is_container=(@k='t'), parent_id=NULLIF(@p,'');
LOAD DATA LOCAL INFILE 'projects_computed.csv' INTO TABLE stg_projects_computed FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,@t,planned,elapsed);
LOAD DATA LOCAL INFILE 'tasks_computed.csv' INTO TABLE stg_tasks_computed FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,@k,@p,@j,planned,elapsed);
LOAD DATA LOCAL INFILE 'declarations.csv' INTO TABLE declarations FIELDS TERMINATED BY ',' IGNORE 1 LINES
 (id,@c,work_date,duration_ns,source,user_id,task_id) SET created_at=LEFT(@c,19);

-- Text durations such as '-38h30m0s' converted to hours
CREATE FUNCTION to_hours(x VARCHAR(30)) RETURNS DECIMAL(14,4) DETERMINISTIC
RETURN IF(LEFT(x,1)='-',-1,1) * (
    COALESCE(REPLACE(REGEXP_SUBSTR(x,'[0-9]+h'),'h','')+0, 0)
  + COALESCE(REPLACE(REGEXP_SUBSTR(x,'[0-9]+m'),'m','')+0, 0)/60
  + COALESCE(REPLACE(REGEXP_SUBSTR(x,'[0-9.]+s'),'s','')+0, 0)/3600);

CREATE TABLE project_hours (id CHAR(36) PRIMARY KEY, planned_h DECIMAL(14,4), elapsed_h DECIMAL(14,4))
 SELECT id, to_hours(planned) planned_h, to_hours(elapsed) elapsed_h FROM stg_projects_computed;
CREATE TABLE task_hours (id CHAR(36) PRIMARY KEY, planned_h DECIMAL(14,4), elapsed_h DECIMAL(14,4))
 SELECT id, to_hours(planned) planned_h, to_hours(elapsed) elapsed_h FROM stg_tasks_computed;
DROP TABLE stg_projects_computed, stg_tasks_computed;

-- Approved cleaning rule: work date 2017-07-04..2024-10-10 and 0 < hours < 24.
-- One row per user per day (this is the base table for all activity KPIs).
CREATE TABLE user_day (user_id CHAR(36), team_id CHAR(36), work_date DATE, entries INT, hours DECIMAL(12,4),
  PRIMARY KEY (user_id, work_date), KEY (team_id, work_date), KEY (work_date));
INSERT INTO user_day
SELECT d.user_id, u.team_id, d.work_date, COUNT(*), SUM(d.duration_ns)/3.6e12
FROM declarations d JOIN users u ON u.id = d.user_id
WHERE d.work_date BETWEEN '2017-07-04' AND '2024-10-10'
  AND d.duration_ns > 0 AND d.duration_ns < 86400000000000
GROUP BY d.user_id, u.team_id, d.work_date;

-- Load checks: compare with the Phase 1 counts
SELECT (SELECT COUNT(*) FROM teams) teams, (SELECT COUNT(*) FROM users) users,
  (SELECT COUNT(*) FROM projects) projects, (SELECT COUNT(*) FROM tasks) tasks,
  (SELECT COUNT(*) FROM declarations) declarations, (SELECT SUM(entries) FROM user_day) valid_entries,
  (SELECT COUNT(DISTINCT user_id) FROM user_day) valid_users;
