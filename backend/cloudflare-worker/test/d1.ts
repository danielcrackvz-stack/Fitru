import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

type SqlValor = string | number | null;

class Sentencia {
  constructor(
    private readonly db: DatabaseSync,
    private readonly sql: string,
    private readonly params: SqlValor[] = [],
  ) {}

  bind(...params: SqlValor[]) {
    return new Sentencia(this.db, this.sql, params);
  }

  async first<T>() {
    const fila = this.db.prepare(this.sql).get(...this.params) as T | undefined;
    return fila ?? null;
  }

  async run() {
    const info = this.db.prepare(this.sql).run(...this.params);
    return { success: true, meta: { changes: Number(info.changes) } };
  }

  async all<T>() {
    const results = this.db.prepare(this.sql).all(...this.params) as T[];
    return { results };
  }
}

export function crearD1Memoria(): D1Database {
  const db = new DatabaseSync(":memory:");
  const raiz = join(dirname(fileURLToPath(import.meta.url)), "..");
  db.exec(readFileSync(join(raiz, "migrations/0001_recargas_qr.sql"), "utf8"));
  return {
    prepare(sql: string) {
      return new Sentencia(db, sql);
    },
  } as unknown as D1Database;
}

export function entornoPrueba(db: D1Database): Env {
  return {
    DB: db,
    BANECO_BASE_URL: "https://banco.test/ApiGateway/",
    BANECO_USER: "comercio",
    BANECO_PASSWORD: "secreto",
    BANECO_AES_KEY: "40A318B299F245C2B697176723088629",
    BANECO_CUENTA_ABONO: "1234567890",
    SUBI_SESSION_SECRET: "sesion-secreto-de-prueba-32bytes!!",
    SUBI_APP_KEY: "app-key-prueba",
    ADMIN_TOKEN: "admin-prueba",
  };
}
