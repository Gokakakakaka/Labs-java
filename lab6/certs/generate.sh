#!/usr/bin/env bash
# Цепочка: root.crt -> intermediate (courseca в ca.p12) -> server (конечный сертификат).
# Если рядом лежат ПРЕДОСТАВЛЕННЫЕ root.crt и ca.p12 (alias courseca, пароль courseCAPass) - используются они.
# Иначе генерируются учебные заглушки с теми же alias/паролем.
set -euo pipefail
export LC_ALL=C.UTF-8 JAVA_TOOL_OPTIONS="-Dfile.encoding=UTF-8 -Dsun.jnu.encoding=UTF-8"
cd "$(dirname "$0")"

STUDENT_ID="1БАС24022"
CA_ALIAS="courseca"
CA_PASS="courseCAPass"
SRV_ALIAS="bas24022-server"
SRV_PASS="Bas24022Tls"
SRV_STORE="../src/main/resources/tls/server.p12"

if [[ ! -f root.crt || ! -f ca.p12 ]]; then
  echo ">> Предоставленные root.crt/ca.p12 не найдены - создаю заглушки"
  rm -f root.p12 root.crt ca.p12
  keytool -genkeypair -alias lab5root -keyalg RSA -keysize 4096 -validity 3650 \
    -dname "CN=Lab5 Root $STUDENT_ID, O=Lab5 $STUDENT_ID, C=RU" \
    -ext bc:c -ext ku:c=keyCertSign,cRLSign \
    -keystore root.p12 -storetype PKCS12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  keytool -exportcert -rfc -alias lab5root -keystore root.p12 -storepass "$CA_PASS" -file root.crt
  keytool -genkeypair -alias "$CA_ALIAS" -keyalg RSA -keysize 3072 -validity 1825 \
    -dname "CN=Lab5 Intermediate $STUDENT_ID, O=Lab5 $STUDENT_ID, C=RU" \
    -keystore ca.p12 -storetype PKCS12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  keytool -certreq -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -file ca.csr
  keytool -gencert -alias lab5root -keystore root.p12 -storepass "$CA_PASS" -infile ca.csr -rfc \
    -validity 1825 -ext bc:c=ca:true,pathlen:0 -ext ku:c=keyCertSign,cRLSign -outfile ca-signed.crt
  keytool -importcert -noprompt -alias lab5root -file root.crt -keystore ca.p12 -storepass "$CA_PASS"
  cat ca-signed.crt root.crt >ca-chain.pem
  keytool -importcert -noprompt -alias "$CA_ALIAS" -file ca-chain.pem -keystore ca.p12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  rm -f ca.csr ca-signed.crt ca-chain.pem
fi

# Корневой сертификат, который берём из root.crt (на случай если его нет в ca.p12)
keytool -importcert -noprompt -alias lab5root -file root.crt -keystore ca.p12 -storepass "$CA_PASS" >/dev/null 2>&1 || true
keytool -exportcert -rfc -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -file intermediate.crt

# Конечный сертификат (подписан промежуточным CA)
rm -f server.p12 server.csr server.crt chain.pem
keytool -genkeypair -alias "$SRV_ALIAS" -keyalg RSA -keysize 2048 -validity 365 \
  -dname "CN=localhost, OU=$STUDENT_ID, O=Lab5 $STUDENT_ID, C=RU" \
  -ext "san=dns:localhost,ip:127.0.0.1" -ext eku=serverAuth \
  -keystore server.p12 -storetype PKCS12 -storepass "$SRV_PASS" -keypass "$SRV_PASS"
keytool -certreq -alias "$SRV_ALIAS" -keystore server.p12 -storepass "$SRV_PASS" -ext "san=dns:localhost,ip:127.0.0.1" -file server.csr
keytool -gencert -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -keypass "$CA_PASS" \
  -infile server.csr -rfc -validity 365 \
  -ext "san=dns:localhost,ip:127.0.0.1" -ext eku=serverAuth -ext ku:c=digitalSignature,keyEncipherment \
  -outfile server.crt
# server + intermediate + root в одну цепочку и импорт в хранилище сервиса
cat server.crt intermediate.crt root.crt >chain.pem
keytool -importcert -noprompt -alias "$SRV_ALIAS" -file chain.pem -keystore server.p12 -storepass "$SRV_PASS" -keypass "$SRV_PASS"
rm -f server.csr chain.pem
mkdir -p "$(dirname "$SRV_STORE")" && cp server.p12 "$SRV_STORE"

echo ">> Проверка цепочки"
openssl verify -CAfile root.crt -untrusted intermediate.crt server.crt
