PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    email TEXT NOT NULL COLLATE NOCASE UNIQUE,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('donor', 'ngo', 'admin')),
    phone TEXT NOT NULL DEFAULT '',
    donor_type TEXT,
    organization_name TEXT,
    organization_description TEXT,
    address TEXT,
    latitude REAL,
    longitude REAL,
    avatar_url TEXT,
    is_verified INTEGER NOT NULL DEFAULT 0,
    verification_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (verification_status IN ('pending', 'approved', 'rejected')),
    is_active INTEGER NOT NULL DEFAULT 1,
    created_by TEXT,
    rejection_reason TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS pending_registrations (
    email TEXT PRIMARY KEY COLLATE NOCASE,
    name TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('donor', 'ngo')),
    phone TEXT NOT NULL DEFAULT '',
    donor_type TEXT,
    organization_name TEXT,
    organization_description TEXT,
    address TEXT,
    latitude REAL,
    longitude REAL,
    code_hash TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    attempts_used INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS donations (
    id TEXT PRIMARY KEY,
    donor_id TEXT NOT NULL REFERENCES users(id),
    donor_name TEXT NOT NULL,
    donor_type TEXT,
    selection_mode TEXT NOT NULL DEFAULT 'donor'
        CHECK (selection_mode IN ('donor', 'system')),
    ngo_id TEXT REFERENCES users(id),
    ngo_name TEXT,
    emergency_request_id TEXT,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    food_type TEXT NOT NULL,
    meal_type TEXT NOT NULL DEFAULT 'both',
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit TEXT NOT NULL DEFAULT 'servings',
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'delivered', 'rejected', 'expired')),
    pickup_address TEXT NOT NULL,
    pickup_latitude REAL,
    pickup_longitude REAL,
    delivery_address TEXT,
    delivery_latitude REAL,
    delivery_longitude REAL,
    delivery_at TEXT,
    expiry_date TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    delivered_at TEXT,
    rejection_reason TEXT,
    FOREIGN KEY (emergency_request_id) REFERENCES emergency_requests(id)
        DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS donation_ngo_rejections (
    donation_id TEXT NOT NULL REFERENCES donations(id) ON DELETE CASCADE,
    ngo_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reason TEXT NOT NULL DEFAULT '',
    rejected_at TEXT NOT NULL,
    PRIMARY KEY (donation_id, ngo_id)
);

CREATE TABLE IF NOT EXISTS emergency_requests (
    id TEXT PRIMARY KEY,
    ngo_id TEXT NOT NULL REFERENCES users(id),
    ngo_name TEXT NOT NULL,
    meal_type TEXT NOT NULL,
    food_type TEXT NOT NULL DEFAULT 'any',
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    fulfilled_quantity INTEGER NOT NULL DEFAULT 0,
    ngo_address TEXT NOT NULL,
    ngo_latitude REAL,
    ngo_longitude REAL,
    radius_km REAL NOT NULL DEFAULT 30,
    status TEXT NOT NULL DEFAULT 'open'
        CHECK (status IN ('open', 'assigned', 'fulfilled', 'closed', 'expired')),
    donor_id TEXT REFERENCES users(id),
    donor_name TEXT,
    donation_id TEXT REFERENCES donations(id),
    expiry_date TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS delivery_challenges (
    donation_id TEXT PRIMARY KEY REFERENCES donations(id) ON DELETE CASCADE,
    donor_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    ngo_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    code_hash TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    attempts_remaining INTEGER NOT NULL DEFAULT 5,
    sent_at TEXT NOT NULL,
    window_started_at TEXT NOT NULL,
    sends_in_window INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS sms_outbox (
    id TEXT PRIMARY KEY,
    recipient_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    recipient_phone TEXT NOT NULL,
    donation_id TEXT NOT NULL REFERENCES donations(id) ON DELETE CASCADE,
    body TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL,
    is_read INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS notifications (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    type TEXT NOT NULL DEFAULT 'general',
    donation_id TEXT,
    emergency_request_id TEXT,
    is_read INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_users_role_status ON users(role, verification_status);
CREATE INDEX IF NOT EXISTS idx_donations_donor_created ON donations(donor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_donations_ngo_updated ON donations(ngo_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_donations_status_expiry ON donations(status, expiry_date);
CREATE INDEX IF NOT EXISTS idx_emergencies_ngo_created ON emergency_requests(ngo_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_emergencies_status_expiry ON emergency_requests(status, expiry_date);
CREATE INDEX IF NOT EXISTS idx_notifications_user_created ON notifications(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sms_inbox_user_created ON sms_outbox(recipient_user_id, created_at DESC);
