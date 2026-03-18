-- Включаем расширение для работы с UUID, если оно еще не включено
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 1. Campus
CREATE TABLE campus (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name VARCHAR(255) NOT NULL,
    location VARCHAR(255) -- Тип Location заменен на VARCHAR, так как в PG нет нативного типа Location без расширений постгис
);

-- 2. Faculty
CREATE TABLE faculty (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campus_id UUID NOT NULL,
    name VARCHAR(255) NOT NULL,
    CONSTRAINT fk_faculty_campus
        FOREIGN KEY (campus_id)
        REFERENCES campus(id)
        ON DELETE CASCADE
);

-- 3. "Group" (Переименовано в user_group, так как GROUP - зарезервированное слово в SQL)
CREATE TABLE user_group (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    faculty_id UUID NOT NULL,
    name VARCHAR(255) NOT NULL,
    CONSTRAINT fk_group_faculty
        FOREIGN KEY (faculty_id)
        REFERENCES faculty(id)
        ON DELETE CASCADE
);

-- 4. Role
-- Поле abilities ( Abilities ) представлено как JSONB для гибкости хранения списка прав
CREATE TABLE role (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name VARCHAR(255) NOT NULL,
    abilities JSONB DEFAULT '[]'::jsonb
);

-- 5. User
-- Поле Group ссылается на user_group
CREATE TABLE "user" (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(), -- Изменено с string на UUID для консистентности с другими таблицами
    fio VARCHAR(255) NOT NULL,
    level VARCHAR(50),
    year INT,
    password_hash VARCHAR(255) NOT NULL,
    group_id UUID,
    email VARCHAR(255) UNIQUE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    is_council_member BOOLEAN DEFAULT FALSE,
    CONSTRAINT fk_user_group
        FOREIGN KEY (group_id)
        REFERENCES user_group(id)
        ON DELETE SET NULL -- Пользователь остается, но теряет привязку к группе при её удалении (или CASCADE, если нужно удалять пользователя)
);

-- 6. Election
CREATE TABLE election (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title VARCHAR(255) NOT NULL,
    description TEXT,
    start_time TIMESTAMP WITH TIME ZONE NOT NULL,
    end_time TIMESTAMP WITH TIME ZONE NOT NULL,
    status VARCHAR(50) DEFAULT 'draft', -- draft, active, completed, cancelled
    created_by UUID NOT NULL,
    CONSTRAINT fk_election_creator
        FOREIGN KEY (created_by)
        REFERENCES "user"(id)
        ON DELETE CASCADE
);

-- 7. UserRole (Связующая таблица многие-ко-многим с дополнительным полем election_id)
CREATE TABLE user_role (
    user_id UUID NOT NULL,
    role_id UUID NOT NULL,
    election_id UUID, -- Может быть NULL, если роль постоянная, а не выборная
    PRIMARY KEY (user_id, role_id, election_id),
    CONSTRAINT fk_ur_user
        FOREIGN KEY (user_id)
        REFERENCES "user"(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_ur_role
        FOREIGN KEY (role_id)
        REFERENCES role(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_ur_election
        FOREIGN KEY (election_id)
        REFERENCES election(id)
        ON DELETE CASCADE
);

-- 8. Option
CREATE TABLE option (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    election_id UUID NOT NULL,
    text TEXT NOT NULL,
    CONSTRAINT fk_option_election
        FOREIGN KEY (election_id)
        REFERENCES election(id)
        ON DELETE CASCADE
);

-- 9. Vote
CREATE TABLE vote (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    election_id UUID NOT NULL,
    -- В реальной системе здесь также нужен user_id для предотвращения двойного голосования, 
    но согласно вашей схеме связь идет через Proof или неявно. 
    -- Добавим user_id для целостности, если требуется аудит "кто голосовал" (даже если зашифровано), 
    либо оставим только election_id, если анонимность абсолютная до этапа расшифровки.
    -- Исходя из схемы: Vote ||--|| AuditLog (записывает факт), значит пользователь должен быть идентифицируем в логах.
    voter_id UUID NOT NULL, 
    encrypted_vote TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_vote_election
        FOREIGN KEY (election_id)
        REFERENCES election(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_vote_user
        FOREIGN KEY (voter_id)
        REFERENCES "user"(id)
        ON DELETE CASCADE
);

-- 10. Proof
CREATE TABLE proof (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    vote_id UUID NOT NULL UNIQUE, -- Один к одному с голосом
    proof_data TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    user_id UUID NOT NULL, -- Ссылка на пользователя, получившего доказательство
    CONSTRAINT fk_proof_vote
        FOREIGN KEY (vote_id)
        REFERENCES vote(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_proof_user
        FOREIGN KEY (user_id)
        REFERENCES "user"(id)
        ON DELETE CASCADE
);

-- 11. AuditLog
CREATE TABLE audit_log (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID, -- Может быть NULL для системных действий
    action VARCHAR(255) NOT NULL,
    timestamp TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    details TEXT,
    -- Связи с Vote, Appeal, Session реализуются через детали или отдельные поля, 
    -- так как в диаграмме они показаны как отдельные линии, но в реляционной БД лучше иметь явные FK, если нужно жесткое связывание.
    -- Однако, одна запись лога может относиться только к одному объекту. 
    -- Для универсальности оставим текстовое описание или добавим колонки ID объектов, если требуется строгая ссылка.
    -- Ниже добавлены опциональные ссылки для строгой целостности, если лог создается строго под объект:
    related_vote_id UUID,
    related_appeal_id UUID,
    related_session_id UUID,
    
    CONSTRAINT fk_audit_user
        FOREIGN KEY (user_id)
        REFERENCES "user"(id)
        ON DELETE SET NULL,
    CONSTRAINT fk_audit_vote
        FOREIGN KEY (related_vote_id)
        REFERENCES vote(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_audit_appeal
        FOREIGN KEY (related_appeal_id)
        REFERENCES appeal(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_audit_session
        FOREIGN KEY (related_session_id)
        REFERENCES session(id)
        ON DELETE CASCADE
);

-- 12. Appeal
CREATE TABLE appeal (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL,
    election_id UUID NOT NULL,
    message TEXT NOT NULL,
    status VARCHAR(50) DEFAULT 'pending',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_appeal_user
        FOREIGN KEY (user_id)
        REFERENCES "user"(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_appeal_election
        FOREIGN KEY (election_id)
        REFERENCES election(id)
        ON DELETE CASCADE
);

-- 13. Session
CREATE TABLE session (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL,
    token VARCHAR(255) UNIQUE NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT fk_session_user
        FOREIGN KEY (user_id)
        REFERENCES "user"(id)
        ON DELETE CASCADE
);

-- Индексы для производительности (рекомендация)
CREATE INDEX idx_vote_election ON vote(election_id);
CREATE INDEX idx_vote_user ON vote(voter_id);
CREATE INDEX idx_audit_timestamp ON audit_log(timestamp);
CREATE INDEX idx_session_token ON session(token);
CREATE INDEX idx_user_email ON "user"(email);
