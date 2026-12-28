const encoder = new TextEncoder();

function bytesABase64Url(bytes: Uint8Array): string {
  let binario = "";
  for (const byte of bytes) binario += String.fromCharCode(byte);
  return btoa(binario).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function base64UrlABytes(texto: string): Uint8Array {
  const relleno = texto.replaceAll("-", "+").replaceAll("_", "/");
  const pad = relleno + "=".repeat((4 - (relleno.length % 4)) % 4);
  const binario = atob(pad);
  const bytes = new Uint8Array(binario.length);
  for (let i = 0; i < binario.length; i++) bytes[i] = binario.charCodeAt(i);
  return bytes;
}

async function hmac(secreto: string, dato: string): Promise<Uint8Array> {
  const clave = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secreto),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return new Uint8Array(await crypto.subtle.sign("HMAC", clave, encoder.encode(dato)));
}

export async function igualesSeguros(a: string, b: string): Promise<boolean> {
  const aa = encoder.encode(a);
  const bb = encoder.encode(b);
  if (aa.length !== bb.length) {
    await crypto.subtle.digest("SHA-256", aa);
    return false;
  }
  const subtle = crypto.subtle as SubtleCrypto & {
    timingSafeEqual?: (x: BufferSource, y: BufferSource) => boolean;
  };
  if (typeof subtle.timingSafeEqual === "function") {
    return subtle.timingSafeEqual(aa, bb);
  }
  let diff = 0;
  for (let i = 0; i < aa.length; i++) diff |= aa[i] ^ bb[i];
  return diff === 0;
}

export type SesionSubi = {
  sub: string;
  tel?: string;
  exp: number;
};

export async function firmarSesion(
  secreto: string,
  cuentaId: string,
  telefono: string | undefined,
  ahoraSeg = Math.floor(Date.now() / 1000),
  ttlSeg = 60 * 60 * 12,
): Promise<string> {
  const encabezado = bytesABase64Url(encoder.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const cuerpo = bytesABase64Url(
    encoder.encode(
      JSON.stringify({
        sub: cuentaId,
        tel: telefono,
        iat: ahoraSeg,
        exp: ahoraSeg + ttlSeg,
      }),
    ),
  );
  const firma = bytesABase64Url(await hmac(secreto, `${encabezado}.${cuerpo}`));
  return `${encabezado}.${cuerpo}.${firma}`;
}

export async function leerSesion(secreto: string, token: string): Promise<SesionSubi | null> {
  const partes = token.split(".");
  if (partes.length !== 3) return null;
  const [encabezado, cuerpo, firma] = partes;
  const esperada = bytesABase64Url(await hmac(secreto, `${encabezado}.${cuerpo}`));
  if (!(await igualesSeguros(firma, esperada))) return null;
  try {
    const json = JSON.parse(new TextDecoder().decode(base64UrlABytes(cuerpo))) as {
      sub?: unknown;
      tel?: unknown;
      exp?: unknown;
    };
    if (typeof json.sub !== "string" || json.sub.trim() === "") return null;
    if (typeof json.exp !== "number" || json.exp * 1000 <= Date.now()) return null;
    return {
      sub: json.sub,
      tel: typeof json.tel === "string" ? json.tel : undefined,
      exp: json.exp,
    };
  } catch {
    return null;
  }
}

export function bearerDe(request: Request): string | null {
  const auth = request.headers.get("Authorization");
  if (auth?.toLowerCase().startsWith("bearer ")) return auth.slice(7).trim();
  const sesion = request.headers.get("X-Subi-Session")?.trim();
  return sesion && sesion.length > 0 ? sesion : null;
}

export function appKeyDe(request: Request): string | null {
  const auth = request.headers.get("Authorization");
  if (auth?.toLowerCase().startsWith("bearer ")) return auth.slice(7).trim();
  const clave = request.headers.get("X-Subi-App-Key")?.trim();
  return clave && clave.length > 0 ? clave : null;
}
