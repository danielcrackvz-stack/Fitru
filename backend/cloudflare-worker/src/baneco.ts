import { cifrarBaneco } from "./aes";
import { mensajeDe, responseCodeDe } from "./pago";

export type FetchLike = typeof fetch;

export class ErrorBaneco extends Error {
  constructor(
    message: string,
    readonly codigoHttp?: number,
    readonly responseCode?: number | null,
  ) {
    super(message);
    this.name = "ErrorBaneco";
  }
}

type TokenCache = { token: string; venceEn: number };

export class ClienteBaneco {
  constructor(
    private readonly env: Env,
    private readonly fetchImpl: FetchLike = fetch,
  ) {}

  private uri(camino: string): string {
    const base = this.env.BANECO_BASE_URL.endsWith("/")
      ? this.env.BANECO_BASE_URL
      : `${this.env.BANECO_BASE_URL}/`;
    return `${base}${camino}`;
  }

  private async leerTokenCache(): Promise<string | null> {
    const fila = await this.env.DB.prepare(
      "SELECT token, vence_en FROM baneco_token WHERE id = 1",
    ).first<TokenCache & { vence_en: number; token: string }>();
    if (!fila) return null;
    if (fila.vence_en <= Date.now()) return null;
    return fila.token;
  }

  private async guardarToken(token: string, venceEn: number): Promise<void> {
    await this.env.DB.prepare(
      `INSERT INTO baneco_token (id, token, vence_en) VALUES (1, ?, ?)
       ON CONFLICT(id) DO UPDATE SET token = excluded.token, vence_en = excluded.vence_en`,
    )
      .bind(token, venceEn)
      .run();
  }

  async invalidarToken(): Promise<void> {
    await this.env.DB.prepare("DELETE FROM baneco_token WHERE id = 1").run();
  }

  async autenticar(forzar = false): Promise<string> {
    if (!forzar) {
      const cache = await this.leerTokenCache();
      if (cache) return cache;
    }
    const password = await cifrarBaneco(this.env.BANECO_PASSWORD, this.env.BANECO_AES_KEY);
    const respuesta = await this.fetchImpl(this.uri("api/authentication/authenticate"), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        userName: this.env.BANECO_USER,
        password,
      }),
    });
    const json = await this.jsonDe(respuesta);
    this.exigirExito(json, respuesta.status, "El banco no aceptó el ingreso.");
    const token = typeof json.token === "string" ? json.token : "";
    if (!token) throw new ErrorBaneco("El banco no devolvió un token.", respuesta.status);
    await this.guardarToken(token, Date.now() + 25 * 60 * 1000);
    return token;
  }

  async pedir(
    camino: string,
    init: RequestInit,
    reintento = true,
  ): Promise<{ respuesta: Response; json: Record<string, unknown> }> {
    const token = await this.autenticar();
    const headers = new Headers(init.headers);
    headers.set("Authorization", `Bearer ${token}`);
    if (init.body && !headers.has("Content-Type")) {
      headers.set("Content-Type", "application/json");
    }
    const respuesta = await this.fetchImpl(this.uri(camino), { ...init, headers });
    if (respuesta.status === 401 && reintento) {
      await this.invalidarToken();
      await this.autenticar(true);
      return this.pedir(camino, init, false);
    }
    const json = await this.jsonDe(respuesta);
    return { respuesta, json };
  }

  async jsonDe(respuesta: Response): Promise<Record<string, unknown>> {
    const texto = await respuesta.text();
    if (!texto.trim()) return {};
    try {
      const datos = JSON.parse(texto) as unknown;
      if (datos && typeof datos === "object" && !Array.isArray(datos)) {
        return datos as Record<string, unknown>;
      }
    } catch {
      throw new ErrorBaneco("El banco devolvió una respuesta que no es JSON.", respuesta.status);
    }
    throw new ErrorBaneco("El banco devolvió una respuesta inesperada.", respuesta.status);
  }

  exigirExito(json: Record<string, unknown>, codigoHttp: number, respaldo: string): void {
    if (codigoHttp === 401) {
      throw new ErrorBaneco(mensajeDe(json, "La sesión con el banco venció."), 401, responseCodeDe(json));
    }
    if (codigoHttp < 200 || codigoHttp >= 300) {
      throw new ErrorBaneco(
        mensajeDe(json, `El banco respondió HTTP ${codigoHttp}.`),
        codigoHttp,
        responseCodeDe(json),
      );
    }
    const codigo = responseCodeDe(json);
    if (codigo != null && codigo !== 0) {
      throw new ErrorBaneco(mensajeDe(json, respaldo), codigoHttp, codigo);
    }
  }
}
