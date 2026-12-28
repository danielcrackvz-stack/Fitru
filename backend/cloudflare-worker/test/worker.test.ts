import { beforeEach, describe, expect, it } from "vitest";
import { crearApp } from "../src/app";
import { crearD1Memoria, entornoPrueba } from "./d1";

type Llamada = { url: string; method: string; body: string; auth: string | null };

function json(datos: unknown, status = 200) {
  return new Response(JSON.stringify(datos), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

describe("puente QR", () => {
  let env: Env;
  let llamadas: Llamada[];
  let autenticaciones: number;
  let fallarUnaVez: boolean;
  let fetchImpl: typeof fetch;

  beforeEach(() => {
    env = entornoPrueba(crearD1Memoria());
    llamadas = [];
    autenticaciones = 0;
    fallarUnaVez = false;
    fetchImpl = async (input, init) => {
      const url = String(input);
      const method = (init?.method ?? "GET").toUpperCase();
      const body = typeof init?.body === "string" ? init.body : "";
      const headers = new Headers(init?.headers);
      llamadas.push({ url, method, body, auth: headers.get("Authorization") });
      if (url.endsWith("/authenticate")) {
        autenticaciones += 1;
        return json({ token: `jwt-${autenticaciones}`, responseCode: 0, message: "" });
      }
      if (fallarUnaVez && headers.get("Authorization") === "Bearer jwt-1") {
        fallarUnaVez = false;
        return json({ message: "expired" }, 401);
      }
      if (url.endsWith("/generateQR")) {
        return json({
          qrId: "qr-100",
          qrImage: "imagen",
          responseCode: 0,
          message: "",
        });
      }
      if (url.includes("/v2/statusQR/")) {
        return json({
          statusQrCode: 1,
          payment: [
            {
              qrId: "qr-100",
              transactionId: "999",
              paymentDate: "2026-12-28T00:00:00",
              paymentTime: "11:22:33",
              currency: "BOB",
              amount: 20,
              senderBankCode: "1016",
              senderName: "PEDRO PEREZ",
            },
          ],
          responseCode: 0,
          message: "",
        });
      }
      if (url.endsWith("/cancelQR")) {
        return json({ responseCode: 0, message: "" });
      }
      if (url.includes("/v2/paidQR/")) {
        return json({
          paymentList: [
            {
              qrId: "qr-100",
              amount: 20,
              currency: "BOB",
              senderBankCode: "1016",
              senderName: "PEDRO PEREZ",
              paymentDate: "2026-12-28T00:00:00",
              paymentTime: "11:22:33",
            },
          ],
          responseCode: 0,
          message: "",
        });
      }
      return json({ message: "no mock" }, 500);
    };
  });

  async function sesion(cuentaId = "pasajero-demo") {
    const app = crearApp({ fetchImpl, ahora: () => new Date("2026-12-28T12:00:00Z") });
    const respuesta = await app.fetch(
      new Request("https://subi.test/api/auth/sesion", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: "Bearer app-key-prueba",
        },
        body: JSON.stringify({ cuentaId, telefono: "70123445" }),
      }),
      env,
    );
    const datos = (await respuesta.json()) as { token: string };
    return { app, token: datos.token };
  }

  it("health responde ok", async () => {
    const app = crearApp({ fetchImpl });
    const respuesta = await app.fetch(new Request("https://subi.test/api/health"), env);
    expect(respuesta.status).toBe(200);
    expect(await respuesta.json()).toMatchObject({ ok: true, fase: 1 });
  });

  it("generar exige sesión y no confía en cuentaId del cuerpo", async () => {
    const app = crearApp({ fetchImpl });
    const sinAuth = await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ monto: 20, cuentaId: "otra" }),
      }),
      env,
    );
    expect(sinAuth.status).toBe(401);

    const { app: appAuth, token } = await sesion("pasajero-demo");
    const ok = await appAuth.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20, descripcion: "Recarga Subí", cuentaId: "otra" }),
      }),
      env,
    );
    expect(ok.status).toBe(200);
    const generado = llamadas.find((l) => l.url.endsWith("/generateQR"));
    expect(generado).toBeTruthy();
    const cuerpo = JSON.parse(generado!.body) as { amount: unknown };
    expect(cuerpo.amount).toBe(20);
    expect(typeof cuerpo.amount).toBe("number");
    const fila = await env.DB.prepare("SELECT cuenta_id, monto, estado FROM recargas_qr WHERE qr_id = ?")
      .bind("qr-100")
      .first<{ cuenta_id: string; monto: number; estado: number }>();
    expect(fila?.cuenta_id).toBe("pasajero-demo");
    expect(fila?.monto).toBe(20);
    expect(fila?.estado).toBe(0);
  });

  it("el webhook acredita una sola vez aunque llegue dos veces", async () => {
    const { app, token } = await sesion();
    await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    const pago = {
      payment: {
        qrId: "qr-100",
        amount: 20,
        currency: "BOB",
        senderBankCode: "1016",
        senderName: "PEDRO PEREZ",
        paymentTime: "11:22:33",
        paymentDate: "2026-12-28T00:00:00",
      },
    };
    const uno = await app.fetch(
      new Request("https://subi.test/api/qrsimple/notifyPaymentQR", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(pago),
      }),
      env,
    );
    const dos = await app.fetch(
      new Request("https://subi.test/api/qrsimple/notifyPaymentQR", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(pago),
      }),
      env,
    );
    expect(await uno.json()).toEqual({ responseCode: 0, message: "" });
    expect(await dos.json()).toEqual({ responseCode: 0, message: "" });
    const fila = await env.DB.prepare(
      "SELECT estado, acreditado, sender_name FROM recargas_qr WHERE qr_id = ?",
    )
      .bind("qr-100")
      .first<{ estado: number; acreditado: number; sender_name: string }>();
    expect(fila).toMatchObject({ estado: 1, acreditado: 1, sender_name: "PEDRO PEREZ" });
  });

  it("el webhook rechaza un monto distinto", async () => {
    const { app, token } = await sesion();
    await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    const respuesta = await app.fetch(
      new Request("https://subi.test/api/qrsimple/notifyPaymentQR", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ payment: { qrId: "qr-100", amount: 19.5, currency: "BOB" } }),
      }),
      env,
    );
    expect(respuesta.status).toBe(409);
    const fila = await env.DB.prepare("SELECT acreditado, estado FROM recargas_qr WHERE qr_id = ?")
      .bind("qr-100")
      .first<{ acreditado: number; estado: number }>();
    expect(fila).toMatchObject({ acreditado: 0, estado: 0 });
  });

  it("consultar estado pagado acredita de forma idempotente", async () => {
    const { app, token } = await sesion();
    await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    const uno = await app.fetch(
      new Request("https://subi.test/api/qr/estado/qr-100", {
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    const dos = await app.fetch(
      new Request("https://subi.test/api/qr/estado/qr-100", {
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    expect(uno.status).toBe(200);
    expect(await uno.json()).toMatchObject({
      statusQrCode: 1,
      senderName: "PEDRO PEREZ",
      senderBankCode: "1016",
      paymentTime: "11:22:33",
      acreditado: true,
    });
    expect(await dos.json()).toMatchObject({ statusQrCode: 1, acreditado: true });
    const fila = await env.DB.prepare("SELECT acreditado FROM recargas_qr WHERE qr_id = ?")
      .bind("qr-100")
      .first<{ acreditado: number }>();
    expect(fila?.acreditado).toBe(1);
  });

  it("reautentica al banco si generateQR responde 401", async () => {
    fallarUnaVez = true;
    const { app, token } = await sesion();
    const respuesta = await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    expect(respuesta.status).toBe(200);
    expect(autenticaciones).toBe(2);
  });

  it("cancelar marca el QR como 9", async () => {
    const { app, token } = await sesion();
    await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    const respuesta = await app.fetch(
      new Request("https://subi.test/api/qr/cancelar/qr-100", {
        method: "DELETE",
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    expect(respuesta.status).toBe(200);
    const fila = await env.DB.prepare("SELECT estado FROM recargas_qr WHERE qr_id = ?")
      .bind("qr-100")
      .first<{ estado: number }>();
    expect(fila?.estado).toBe(9);
  });

  it("conciliar exige token de admin y cruza paidQR con D1", async () => {
    const { app, token } = await sesion();
    await app.fetch(
      new Request("https://subi.test/api/qr/generar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ monto: 20 }),
      }),
      env,
    );
    const prohibido = await app.fetch(
      new Request("https://subi.test/api/qr/conciliar/20261228", {
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    expect(prohibido.status).toBe(401);
    const ok = await app.fetch(
      new Request("https://subi.test/api/qr/conciliar/20261228", {
        headers: { Authorization: "Bearer admin-prueba" },
      }),
      env,
    );
    expect(ok.status).toBe(200);
    expect(await ok.json()).toMatchObject({
      fecha: "20261228",
      coinciden: ["qr-100"],
      acreditadosAhora: ["qr-100"],
    });
  });
});
