EXPECT=tls-missing-intermediate; D=/tmp/pki; R=shop.lab:8443:127.0.0.1
TRIAGE=(--url https://shop.lab:8443/ --resolve $R --cacert $D/root.pem)
pki() { rm -rf $D; mkdir -p $D; cd $D || return
  openssl req -x509 -newkey rsa:2048 -nodes -keyout root.key -out root.pem -days 30 -subj "/CN=Lab Root CA"
  openssl req -newkey rsa:2048 -nodes -keyout int.key -out int.csr -subj "/CN=Lab Issuing CA"
  openssl x509 -req -in int.csr -CA root.pem -CAkey root.key -CAcreateserial -days 30 -out int.pem -extfile <(echo 'basicConstraints=critical,CA:TRUE')
  openssl req -newkey rsa:2048 -nodes -keyout leaf.key -out leaf.csr -subj "/CN=shop.lab"
  openssl x509 -req -in leaf.csr -CA int.pem -CAkey int.key -CAcreateserial -days 30 -out leaf.pem -extfile <(echo 'subjectAltName=DNS:shop.lab')
  cat leaf.pem int.pem > full.pem; cd - >/dev/null; }
web() { cp $D/"$1" $D/served.pem
  cat > $D/nginx.conf <<C
pid $D/nginx.pid;
error_log $D/error.log;
events {}
http { access_log off; server { listen 127.0.0.1:8443 ssl; server_name shop.lab; ssl_certificate $D/served.pem; ssl_certificate_key $D/leaf.key; location / { return 200 "ok\n"; } } }
C
  if [ -f $D/nginx.pid ]; then nginx -c $D/nginx.conf -s reload; else nginx -c $D/nginx.conf; fi; sleep 1; }
setup() { pki; web full.pem; }
break_it() { web leaf.pem; }              # renewal installed the leaf without its chain
check() { curl -sS -m 3 --cacert $D/root.pem --resolve $R https://shop.lab:8443/; }
evidence() { echo | openssl s_client -connect 127.0.0.1:8443 -servername shop.lab -CAfile $D/root.pem -showcerts 2>&1 | grep -E 'depth|verify|^ *[0-9] s:|i:|Verify return'; openssl x509 -in $D/served.pem -noout -subject -issuer -dates; }
fix() { web full.pem; }
cleanup() { kill "$(cat $D/nginx.pid)"; rm -rf $D; }
