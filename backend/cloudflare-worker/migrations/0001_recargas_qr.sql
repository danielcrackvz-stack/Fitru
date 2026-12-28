-- Recargas QR de Banco Económico. Un qr_id se acredita una sola vez.

CREATE TABLE IF NOT EXISTS recargas_qr (
  qr_id TEXT PRIMARY KEY,
  transaction_id TEXT NOT NULL UNIQUE,
  cuenta_id TEXT NOT NULL,
  monto REAL NOT NULL CHECK (monto > 0),
  moneda TEXT NOT NULL DEFAULT 'BOB',
  estado INTEGER NOT NULL CHECK (estado IN (0, 1, 9)),
  acreditado INTEGER NOT NULL DEFAULT 0 CHECK (acreditado IN (0, 1)),
  sender_bank_code TEXT,
  sender_name TEXT,
  sender_account TEXT,
  payment_date TEXT,
  payment_time TEXT,
  bank_transaction_id TEXT,
  descripcion TEXT,
  creado_en TEXT NOT NULL,
  vence_en TEXT NOT NULL,
  pagado_en TEXT,
  anulado_en TEXT
);

CREATE INDEX IF NOT EXISTS recargas_qr_cuenta_idx
  ON recargas_qr (cuenta_id, creado_en DESC);

CREATE INDEX IF NOT EXISTS recargas_qr_estado_idx
  ON recargas_qr (estado, creado_en DESC);

CREATE TABLE IF NOT EXISTS baneco_token (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  token TEXT NOT NULL,
  vence_en INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS cuentas_sesion (
  cuenta_id TEXT PRIMARY KEY,
  telefono TEXT,
  creado_en TEXT NOT NULL,
  visto_en TEXT NOT NULL
);
