#!/usr/bin/env bash
# Цепочка из 4 узлов:
#   root.crt (выдан) -> courseca в ca.p12 (выдан) -> СВОЙ промежуточный CA (my-ca.p12) -> СВОЙ конечный (server.p12)
# Если root.crt и ca.p12 не лежат рядом, создаются заглушки (root + courseca) с тем же alias/паролем.
set -euo pipefail
export LC_ALL=C.UTF-8 JAVA_TOOL_OPTIONS="-Dfile.encoding=UTF-8 -Dsun.jnu.encoding=UTF-8"
cd "$(dirname "$0")"

STUDENT_ID="1БАС24022"
CA_ALIAS="courseca"; CA_PASS="courseCAPass"            # выданный Issuing CA
MY_ALIAS="bas24022-ca";  MY_PASS="Bas24022CaPass"      # свой промежуточный CA
SRV_ALIAS="bas24022-server"; SRV_PASS="Bas24022Tls"    # конечный сертификат
SRV_STORE="../src/main/resources/tls/server.p12"

if [[ ! -f root.crt || ! -f ca.p12 ]]; then
  echo ">> Выданные root.crt/ca.p12 не найдены - создаю заглушки (Root + courseca)"
  rm -f root.p12 root.crt ca.p12
  keytool -genkeypair -alias stubroot -keyalg RSA -keysize 4096 -validity 3650 \
    -dname "CN=Stub Root CA, O=Stub, C=RU" -ext bc:c -ext ku:c=keyCertSign,cRLSign \
    -keystore root.p12 -storetype PKCS12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  keytool -exportcert -rfc -alias stubroot -keystore root.p12 -storepass "$CA_PASS" -file root.crt
  keytool -genkeypair -alias "$CA_ALIAS" -keyalg RSA -keysize 3072 -validity 1825 \
    -dname "CN=Stub Issuing CA, O=Stub, C=RU" \
    -keystore ca.p12 -storetype PKCS12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  keytool -certreq -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -file ca.csr
  keytool -gencert -alias stubroot -keystore root.p12 -storepass "$CA_PASS" -infile ca.csr -rfc \
    -validity 1825 -ext bc:c=ca:true,pathlen:1 -ext ku:c=keyCertSign,cRLSign -outfile ca-signed.crt
  keytool -importcert -noprompt -alias stubroot -file root.crt -keystore ca.p12 -storepass "$CA_PASS"
  cat ca-signed.crt root.crt > ca-chain.pem
  keytool -importcert -noprompt -alias "$CA_ALIAS" -file ca-chain.pem -keystore ca.p12 -storepass "$CA_PASS" -keypass "$CA_PASS"
  rm -f ca.csr ca-signed.crt ca-chain.pem
fi

# сертификат выданного Issuing CA (courseca)
keytool -exportcert -rfc -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -file issuing.crt

# --- 3-й узел: СВОЙ промежуточный CA, подписан courseca ---
rm -f my-ca.p12 my-ca.csr my-ca.crt
keytool -genkeypair -alias "$MY_ALIAS" -keyalg RSA -keysize 3072 -validity 1095 \
  -dname "CN=Lab5 Intermediate $STUDENT_ID, O=Lab5 $STUDENT_ID, C=RU" \
  -keystore my-ca.p12 -storetype PKCS12 -storepass "$MY_PASS" -keypass "$MY_PASS"
keytool -certreq -alias "$MY_ALIAS" -keystore my-ca.p12 -storepass "$MY_PASS" -file my-ca.csr
keytool -gencert -alias "$CA_ALIAS" -keystore ca.p12 -storepass "$CA_PASS" -keypass "$CA_PASS" \
  -infile my-ca.csr -rfc -validity 1095 \
  -ext bc:c=ca:true,pathlen:0 -ext ku:c=keyCertSign,cRLSign -outfile my-ca.crt
cat my-ca.crt issuing.crt root.crt > my-ca-chain.pem
keytool -importcert -noprompt -alias "$MY_ALIAS" -file my-ca-chain.pem -keystore my-ca.p12 -storepass "$MY_PASS" -keypass "$MY_PASS"

# --- 4-й узел: СВОЙ конечный сертификат, подписан своим промежуточным CA ---
rm -f server.p12 server.csr server.crt
keytool -genkeypair -alias "$SRV_ALIAS" -keyalg RSA -keysize 2048 -validity 365 \
  -dname "CN=localhost, OU=$STUDENT_ID, O=Lab5 $STUDENT_ID, C=RU" \
  -ext "san=dns:localhost,ip:127.0.0.1" -ext eku=serverAuth \
  -keystore server.p12 -storetype PKCS12 -storepass "$SRV_PASS" -keypass "$SRV_PASS"
keytool -certreq -alias "$SRV_ALIAS" -keystore server.p12 -storepass "$SRV_PASS" -ext "san=dns:localhost,ip:127.0.0.1" -file server.csr
keytool -gencert -alias "$MY_ALIAS" -keystore my-ca.p12 -storepass "$MY_PASS" -keypass "$MY_PASS" \
  -infile server.csr -rfc -validity 365 \
  -ext "san=dns:localhost,ip:127.0.0.1" -ext eku=serverAuth -ext ku:c=digitalSignature,keyEncipherment \
  -outfile server.crt
# полная цепочка: server + свой промежуточный + issuing + root
cat server.crt my-ca.crt issuing.crt root.crt > chain.pem
keytool -importcert -noprompt -alias "$SRV_ALIAS" -file chain.pem -keystore server.p12 -storepass "$SRV_PASS" -keypass "$SRV_PASS"
rm -f server.csr my-ca.csr chain.pem my-ca-chain.pem
mkdir -p "$(dirname "$SRV_STORE")" && cp server.p12 "$SRV_STORE"

echo ">> Проверка цепочки (4 узла)"
cat my-ca.crt issuing.crt > untrusted.pem
openssl verify -CAfile root.crt -untrusted untrusted.pem server.crt
rm -f untrusted.pem
