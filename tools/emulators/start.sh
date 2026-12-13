#!/usr/bin/env bash
# Launch only the loopback Firebase emulators. Never use a default Firebase alias.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
fail() { printf 'Falta %s\n' "$1" >&2; exit 1; }
command -v node >/dev/null && node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 20 ? 0 : 1)' ||
  fail 'Node.js 20 o posterior. Se recomienda Node 22.'
command -v firebase >/dev/null && firebase --version >/dev/null ||
  fail 'Firebase CLI. Ejecuta npm install -g firebase-tools.'
command -v java >/dev/null && java -version 2>&1 | awk -F '"' '/version/ { split($2,v,"."); valid=v[1]+0 >= 21 } END { exit !valid }' ||
  fail 'Java 21 o posterior. Instala un JDK y revisa JAVA_HOME.'
work=$(mktemp -d)
# Keep transient Firebase logs and verification links out of the checkout.
trap 'find "$work" -depth -delete' EXIT
cp "$root/firebase.ios-tests.json" "$root/firestore.rules" "$work/"
cd "$work"
node -e '
 const {auth,firestore}=require("./firebase.ios-tests.json").emulators;
 if (auth.host!=="127.0.0.1" || auth.port!==9099 || firestore.host!=="127.0.0.1" || firestore.port!==8080)
   throw Error("Revisa los puertos locales de firebase.ios-tests.json");
'
cat <<'HELP'
Espera a que Auth y Firestore estén listos. En Xcode selecciona Pawly Emuladores y un iPhone simulado.
Usa un correo ficticio terminado en @example.test. Solicita la verificación en Pawly.
Auth imprimirá aquí un enlace local. Ábrelo en el navegador del Mac y confirma el correo.
Vuelve a Pawly y vuelve a iniciar sesión para actualizar el estado. No compartas el enlace.
Pulsa Ctrl+C para terminar. Los datos de esta sesión son temporales.
HELP
firebase emulators:start --only auth,firestore --config firebase.ios-tests.json --project demo-pawly
