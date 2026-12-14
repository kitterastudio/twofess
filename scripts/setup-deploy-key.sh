#!/bin/bash
# db-deploy-ийн түлхүүрийг НЭГ УДАА тохируулна. Эзний Mac дээр ажиллуулна (~/.ssh/kittera серверт нэвтэрдэг).
#   bash scripts/setup-deploy-key.sh
# Хийх зүйл:
#  1) шинэ түлхүүр үүсгэнэ (~/.kittera/deploy_key),
#  2) серверийн root authorized_keys-д нэмнэ, гэхдээ ЗӨВХӨН psql ажиллуулах эрхтэй (command=, shell, port forward хаалттай),
#  3) нууц түлхүүр, серверийн known_hosts-ийг GitHub secret болгоно (gh CLI, kitterastudio-гаар нэвтэрсэн).
# Буцаах: серверийн /root/.ssh/authorized_keys-ээс "kittera-db-deploy" мөрийг устгана.
set -euo pipefail
HOST=api.kittera.com
KEY=~/.kittera/deploy_key
REPOS="kitterastudio/twofess"
mkdir -p ~/.kittera
[ -f "$KEY" ] || ssh-keygen -t ed25519 -N '' -C kittera-db-deploy -f "$KEY"
PUB=$(cat "$KEY.pub")
LINE="command=\"cd /opt/games && docker compose exec -T db psql -U games -d games -v ON_ERROR_STOP=1\",no-pty,no-port-forwarding,no-agent-forwarding,no-X11-forwarding $PUB"
ssh -i ~/.ssh/kittera root@$HOST "grep -q kittera-db-deploy ~/.ssh/authorized_keys || echo '$LINE' >> ~/.ssh/authorized_keys"
KNOWN=$(ssh-keyscan -t ed25519 $HOST 2>/dev/null)
for r in $REPOS; do
  gh secret set KITTERA_DEPLOY_KEY -R "$r" < "$KEY"
  printf '%s' "$KNOWN" | gh secret set KITTERA_KNOWN_HOSTS -R "$r"
done
echo "select 'deploy ok';" | ssh -i "$KEY" root@$HOST && echo "✓ Болсон"
