# Puente QR de Subí (Cloudflare Workers + D1)

Fase 1: cobro con QR Simple de Banco Económico. Las credenciales del banco viven solo en el Worker. La app habla con este puente por HTTPS y una sesión propia.

Los retiros por planilla (`batchPayment/upload`) quedan para la **fase 2**.

## Secretos y variables

Variables públicas en `wrangler.toml`:

- `BANECO_BASE_URL`

Secretos (`wrangler secret put`):

```bash
npx wrangler secret put BANECO_USER
npx wrangler secret put BANECO_PASSWORD
npx wrangler secret put BANECO_AES_KEY
npx wrangler secret put BANECO_CUENTA_ABONO
npx wrangler secret put SUBI_SESSION_SECRET
npx wrangler secret put SUBI_APP_KEY
npx wrangler secret put ADMIN_TOKEN
```

`SUBI_SESSION_SECRET` firma el JWT de la app. `SUBI_APP_KEY` autoriza `POST /api/auth/sesion`. `ADMIN_TOKEN` protege la conciliación.

Para desarrollo local, copiá `.dev.vars.example` a `.dev.vars`.

## Despliegue

```bash
cd backend/cloudflare-worker
npm install
npx wrangler d1 create subi-qr
# Pegá el database_id en wrangler.toml
npx wrangler d1 migrations apply subi-qr --remote
npx wrangler secret put BANECO_USER
npx wrangler secret put BANECO_PASSWORD
npx wrangler secret put BANECO_AES_KEY
npx wrangler secret put BANECO_CUENTA_ABONO
npx wrangler secret put SUBI_SESSION_SECRET
npx wrangler secret put SUBI_APP_KEY
npx wrangler secret put ADMIN_TOKEN
npx wrangler deploy
```

Después del deploy, configurá en Banco Económico la URL de notificación:

`https://<tu-worker>/api/qrsimple/notifyPaymentQR`

La app de producción se arma así (sin credenciales del banco):

```bash
flutter build apk --release --split-per-abi \
  --dart-define=SUBI_BACKEND_URL=https://<tu-worker> \
  --dart-define=SUBI_APP_KEY=...
```

## Endpoints

| Método | Ruta | Auth |
| --- | --- | --- |
| GET | `/api/health` | no |
| POST | `/api/auth/sesion` | `SUBI_APP_KEY` |
| POST | `/api/qr/generar` | sesión |
| GET | `/api/qr/estado/:qrId` | sesión |
| DELETE | `/api/qr/cancelar/:qrId` | sesión |
| POST | `/api/qrsimple/notifyPaymentQR` | banco |
| GET | `/api/qr/conciliar/:fecha` | `ADMIN_TOKEN` |

`cuentaId` sale del JWT, no del cuerpo. Un QR pagado se acredita una sola vez (`acreditado = 1`).

## Tests

```bash
npm install
npm run typecheck
npm test
```

## Fase 2

Retiros del chofer con `POST /api/batchPayment/upload` y `POST /api/notifyStatus`. No forman parte de este puente.
