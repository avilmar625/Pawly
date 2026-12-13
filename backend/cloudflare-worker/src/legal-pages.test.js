import {readFileSync} from "node:fs";
import {describe,expect,it,vi} from "vitest";
import worker from "./index";
import {legalPage} from "./legal-pages";

const request = (path,method="GET") => new Request("https://pawly.test"+path,{method});
const assets = {fetch:vi.fn(async (req) => {
  const page = new URL(req.url).pathname;
  return new Response(readFileSync(new URL("../public"+page+".html",import.meta.url),"utf8"));
})};

describe("public support contact",()=>{
  it("uses the current environment's mailbox in all pages and all public aliases",async()=>{
    for (const address of ["stage@example.test","release+support@example.test"]) {
      for (const path of ["/privacy","/privacy.html","/privacy/","/terms","/terms.html","/terms/","/delete-account","/delete-account/","/delete-account.html"]) {
        const response = await legalPage(request(path),{SUPPORT_EMAIL:address,ASSETS:assets});
        expect(response?.status).toBe(200);
        const html = await response.text();
        expect(html).toContain('href="mailto:'+address+'"');
        expect(html).not.toContain("{{SUPPORT_EMAIL}}");
      }
    }
  });
  it("links the mobile entry point to the visible mailbox and supports HEAD",async()=>{
    const env = {SUPPORT_EMAIL:"team@example.test",ASSETS:assets};
    expect((await legalPage(request("/support"),env))?.headers.get("location")).toBe("https://pawly.test/privacy#contact");
    expect(await (await legalPage(request("/privacy"),env))?.text()).toContain('id="contact"');
    expect(await (await legalPage(request("/terms","HEAD"),env))?.text()).toBe("");
  });
  it("serves no placeholder when configuration is absent or unusable",async()=>{
    for (const email of ["", "invalid address", "bad@example.test\nsecond@example.test"]) {
      expect((await legalPage(request("/privacy"),{SUPPORT_EMAIL:email,ASSETS:assets}))?.status).toBe(503);
    }
    expect(await legalPage(request("/health"),{})).toBeUndefined();
  });
});

describe("Google Play account deletion resource",()=>{
  const env = {SUPPORT_EMAIL:"help+delete@example.test",ASSETS:assets,APP_CHECK_MODE:"enforce"};
  it("offers a public request without an app, sign-in or App Check token",async()=>{
    const page = await worker.fetch(request("/delete-account?email=untrusted@example.test"),env);
    expect(page.status).toBe(200);
    expect(page.headers.get("content-type")).toContain("text/html");
    expect(page.headers.get("x-content-type-options")).toBe("nosniff");
    const html = await page.text();
    for (const text of ["Pawly","Solicitar eliminación de cuenta","Android","iOS",
      "mailto:help+delete@example.test","titular","contraseña","65 minutos","siete últimas copias",
      "mensajes","denuncias",'href="/privacy"']) expect(html).toContain(text);
    expect(html).not.toContain("untrusted@example.test");
    expect(html).not.toContain("{{SUPPORT_EMAIL}}");
    expect(assets.fetch.mock.lastCall[0].url).toBe("https://pawly.test/delete-account");
    const head = await worker.fetch(request("/delete-account","HEAD"),env);
    expect(head.status).toBe(200);
    expect(await head.text()).toBe("");
  });
  it("does not accept deletion commands or publish an unsafe contact",async()=>{
    expect(await legalPage(request("/delete-account","POST"),env)).toBeUndefined();
    for (const SUPPORT_EMAIL of [undefined, 'bad"><script>@example.test']) {
      const response = await worker.fetch(request("/delete-account"),{...env,SUPPORT_EMAIL});
      expect(response.status).toBe(503);
      expect(response.headers.get("cache-control")).toBe("no-store");
    }
  });
});
