interface LegalEnvironment {
  SUPPORT_EMAIL?: string;
  ASSETS?: {fetch(request:Request):Promise<Response>};
}

// Only allow a single public mailbox suitable for both HTML text and a mailto link.
function publicMailbox(value?:string) {
  const email = value?.trim() ?? "";
  return email.length <= 254 && /^[a-z0-9_+-]+(?:\.[a-z0-9_+-]+)*@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i.test(email) ? email : undefined;
}

export async function legalPage(request:Request, env:LegalEnvironment):Promise<Response|undefined> {
  if (request.method !== "GET" && request.method !== "HEAD") return;
  const url = new URL(request.url);
  const route = /^\/(privacy|terms|support|delete-account)(?:\.html|\/)?$/.exec(url.pathname)?.[1];
  if (!route) return;
  const email = publicMailbox(env.SUPPORT_EMAIL);
  if (!email || !env.ASSETS) return new Response("Configura el contacto público de Pawly.",{status:503,headers:{"cache-control":"no-store"}});
  if (route === "support") return Response.redirect(new URL("/privacy#contact",url),302);
  const template = await env.ASSETS.fetch(new Request(new URL("/"+route,url)));
  if (!template.ok) return new Response("Página no disponible.",{status:503});
  const html = (await template.text()).replaceAll("{{SUPPORT_EMAIL}}",email);
  return new Response(request.method === "HEAD" ? null : html,{headers:{
    "content-type":"text/html; charset=utf-8","cache-control":"no-cache","x-content-type-options":"nosniff"
  }});
}
