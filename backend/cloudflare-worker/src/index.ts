import { crearApp } from "./app";

const app = crearApp();

export default {
  fetch: app.fetch,
} satisfies ExportedHandler<Env>;
