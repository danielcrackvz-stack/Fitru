import { describe, expect, it } from "vitest";
import { cifrarBaneco, descifrarBaneco, ivDesdeVector } from "../src/aes";

const LLAVE = "40A318B299F245C2B697176723088629";
const VECTOR = "KJAzqjmwjxIOqVo5J3IH0/7fGmNdzuyszrlqexVSeos=";

describe("AES Baneco", () => {
  it("descifra el vector del manual a 1234", async () => {
    expect(await descifrarBaneco(VECTOR, LLAVE)).toBe("1234");
  });

  it("cifra 1234 con el IV del manual y reproduce el vector", async () => {
    const iv = ivDesdeVector(VECTOR);
    expect(await cifrarBaneco("1234", LLAVE, iv)).toBe(VECTOR);
  });
});
