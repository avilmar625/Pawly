import {readFileSync} from "node:fs";
import {describe,expect,it,vi} from "vitest";
import {legalPage} from "./legal-pages";

const request = (path,method="GET") => new Request("https://pawly.test"+path,{method});
const assets = {fetch:vi.fn(async (req) => {
  const page = new URL(req.url).pathname;
  return new Response(readFileSync(new URL("../public"+page+".html",import.meta.url),"utf8"));
})};

describe("public support contact",()=>{
  it("uses the current environment's mailbox in both pages and all public aliases",async()=>{
    for (const address of ["stage@example.test","release+support@example.test"]) {
      for (const path of ["/privacy","/privacy.html","/privacy/","/terms","/terms.html","/terms/"]) {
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
