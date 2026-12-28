const encoder = new TextEncoder();
const decoder = new TextDecoder();

function bytesABase64(bytes: Uint8Array): string {
  let binario = "";
  for (const byte of bytes) binario += String.fromCharCode(byte);
  return btoa(binario);
}

function base64ABytes(texto: string): Uint8Array {
  const binario = atob(texto);
  const bytes = new Uint8Array(binario.length);
  for (let i = 0; i < binario.length; i++) bytes[i] = binario.charCodeAt(i);
  return bytes;
}

async function claveAes(llaveAscii: string): Promise<CryptoKey> {
  const bytes = encoder.encode(llaveAscii);
  if (bytes.length !== 32) {
    throw new Error("La llave AES tiene que tener 32 caracteres.");
  }
  return crypto.subtle.importKey("raw", bytes, { name: "AES-CBC" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

/** AES-256-CBC: IV de 16 bytes al frente, PKCS7, resultado en base64. */
export async function cifrarBaneco(
  texto: string,
  llaveAscii: string,
  ivFijo?: Uint8Array,
): Promise<string> {
  const iv = ivFijo ?? crypto.getRandomValues(new Uint8Array(16));
  if (iv.length !== 16) throw new Error("El IV tiene que tener 16 bytes.");
  const clave = await claveAes(llaveAscii);
  const cuerpo = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-CBC", iv }, clave, encoder.encode(texto)),
  );
  const salida = new Uint8Array(iv.length + cuerpo.length);
  salida.set(iv, 0);
  salida.set(cuerpo, iv.length);
  return bytesABase64(salida);
}

export async function descifrarBaneco(base64: string, llaveAscii: string): Promise<string> {
  const bytes = base64ABytes(base64);
  if (bytes.length < 17) throw new Error("El texto cifrado es demasiado corto.");
  const iv = bytes.subarray(0, 16);
  const cuerpo = bytes.subarray(16);
  const clave = await claveAes(llaveAscii);
  const plano = await crypto.subtle.decrypt({ name: "AES-CBC", iv }, clave, cuerpo);
  return decoder.decode(plano);
}

export function ivDesdeVector(base64: string): Uint8Array {
  return base64ABytes(base64).subarray(0, 16);
}
