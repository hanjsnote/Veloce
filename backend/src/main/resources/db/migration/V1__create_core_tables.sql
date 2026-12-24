-- 회원 (봇도 같은 테이블을 쓰고 is_bot으로만 구분)
CREATE TABLE users (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email         VARCHAR(255) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    is_bot        BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uk_users_email UNIQUE (email)
);

-- 한정판 드롭 (remaining_quantity가 재고의 원본, Redis는 사본)
CREATE TABLE drops (
    id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name               VARCHAR(100) NOT NULL,
    image_url          VARCHAR(500),
    price              BIGINT       NOT NULL,
    total_quantity     INTEGER      NOT NULL,
    remaining_quantity INTEGER      NOT NULL,
    opens_at           TIMESTAMPTZ  NOT NULL,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT ck_drops_price CHECK (price > 0),
    CONSTRAINT ck_drops_total CHECK (total_quantity > 0),
    CONSTRAINT ck_drops_remaining CHECK (remaining_quantity BETWEEN 0 AND total_quantity)
);

CREATE INDEX ix_drops_opens_at ON drops (opens_at);

-- 주문
CREATE TABLE orders (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_no   VARCHAR(64) NOT NULL,
    user_id    BIGINT      NOT NULL,
    drop_id    BIGINT      NOT NULL,
    status     VARCHAR(20) NOT NULL,
    amount     BIGINT      NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uk_orders_order_no UNIQUE (order_no),
    CONSTRAINT fk_orders_user FOREIGN KEY (user_id) REFERENCES users (id),
    CONSTRAINT fk_orders_drop FOREIGN KEY (drop_id) REFERENCES drops (id),
    CONSTRAINT ck_orders_amount CHECK (amount > 0),
    CONSTRAINT ck_orders_status CHECK (status IN
        ('PENDING', 'PAYING', 'UNKNOWN', 'WAITING_DEPOSIT', 'PAID', 'EXPIRED', 'CANCELLED'))
);

-- 1인 1개: 살아 있는 주문만 (user_id, drop_id) 중복 금지
CREATE UNIQUE INDEX uk_orders_live_user_drop ON orders (user_id, drop_id)
    WHERE status IN ('PENDING', 'PAYING', 'UNKNOWN', 'WAITING_DEPOSIT', 'PAID');

-- 회수 스케줄러용: 만료될 수 있는 주문만 인덱스에 담음
CREATE INDEX ix_orders_expirable ON orders (expires_at)
    WHERE status IN ('PENDING', 'WAITING_DEPOSIT');

-- 내 주문 목록용
CREATE INDEX ix_orders_user_created ON orders (user_id, created_at DESC);

-- 결제 시도 (주문 1 : 결제 시도 N)
CREATE TABLE payments (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT       NOT NULL,
    pg_order_id     VARCHAR(64)  NOT NULL,
    idempotency_key VARCHAR(300) NOT NULL,
    payment_key     VARCHAR(200),
    method          VARCHAR(20),
    status          VARCHAR(20)  NOT NULL,
    amount          BIGINT       NOT NULL,
    failure_code    VARCHAR(100),
    failure_message VARCHAR(500),
    approved_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uk_payments_pg_order_id UNIQUE (pg_order_id),
    CONSTRAINT uk_payments_idempotency_key UNIQUE (idempotency_key),
    CONSTRAINT uk_payments_payment_key UNIQUE (payment_key),
    CONSTRAINT fk_payments_order FOREIGN KEY (order_id) REFERENCES orders (id),
    CONSTRAINT ck_payments_amount CHECK (amount > 0),
    CONSTRAINT ck_payments_method CHECK (method IN ('CARD', 'VIRTUAL_ACCOUNT')),
    CONSTRAINT ck_payments_status CHECK (status IN
        ('READY', 'IN_PROGRESS', 'UNKNOWN', 'WAITING_DEPOSIT', 'DONE', 'FAILED', 'EXPIRED', 'CANCELLED'))
);

-- 진행 중이거나 성공한 결제는 주문당 하나만
CREATE UNIQUE INDEX uk_payments_live_order ON payments (order_id)
    WHERE status IN ('READY', 'IN_PROGRESS', 'UNKNOWN', 'WAITING_DEPOSIT', 'DONE');

CREATE INDEX ix_payments_order ON payments (order_id);