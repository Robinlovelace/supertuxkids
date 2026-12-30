import indexHtml from "../index.html";

const port = Number(process.env.PORT ?? 5173);

const server = Bun.serve({
  port,
  routes: {
    "/": indexHtml,
  },
  development: {
    hmr: true,
    console: true,
  },
});

console.log(`SuperKidsKarts dev server listening at ${server.url}`);
