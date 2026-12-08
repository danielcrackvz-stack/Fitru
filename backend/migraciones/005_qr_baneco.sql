-- Recargas con QR de Banco Económico y retiros del chofer.
-- El qr_id y el transaction_id no se pueden repetir: un aviso del banco
-- no acredita dos veces.

create table if not exists recargas_qr (
  qr_id text primary key,
  transaction_id text not null unique,
  cuenta_id text not null,
  centavos integer not null check (centavos > 0),
  estado text not null check (estado in ('pendiente', 'pagado', 'anulado')),
  banco text,
  titular text,
  creado_en timestamptz not null default now(),
  pagado_en timestamptz
);

create table if not exists retiros (
  id text primary key,
  cuenta_id text not null,
  centavos integer not null check (centavos > 0),
  cuenta_destino text not null,
  tipo_cuenta text not null,
  codigo_banco text not null,
  titular text not null,
  estado text not null,
  creado_en timestamptz not null default now()
);

alter table recargas_qr enable row level security;
alter table retiros enable row level security;

create policy recargas_propias on recargas_qr
  for select using (cuenta_id = current_setting('request.jwt.claim.sub', true));

create policy retiros_propios on retiros
  for select using (cuenta_id = current_setting('request.jwt.claim.sub', true));
