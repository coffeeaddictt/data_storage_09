#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
REDIS_CONTAINER="${REDIS_CONTAINER:-redis}"
OUT=evidence/L7_redis.txt
CMD=evidence/redis_commandes.txt
SEANCE="${SEANCE:-5001}"
PLACES="${PLACES:-100}"
TENTATIVES="${TENTATIVES:-2000}"
CLIENTS="${CLIENTS:-50}"
mkdir -p evidence

if [ -n "${REDIS_LOCAL:-}" ]; then
  rc() { redis-cli "$@"; }
  rb() { redis-benchmark "$@"; }
else
  rc() { docker exec -i "$REDIS_CONTAINER" redis-cli "$@"; }
  rb() { docker exec -i "$REDIS_CONTAINER" redis-benchmark "$@"; }
fi

python3 - "$CMD" <<'EOF'
import json, os, sys
docs = json.load(open(os.path.join("evidence", "seances_enrichies.json"), encoding="utf-8"))
def resp(*a):
    a = [str(x) for x in a]
    return "*%d\r\n" % len(a) + "".join("$%d\r\n%s\r\n" % (len(x.encode("utf-8")), x) for x in a)
with open(sys.argv[1], "w", encoding="utf-8", newline="") as f:
    for d in docs:
        f.write(resp("ZADD", "cinema:classement:site:%d" % d["site_id"], d["places_confirmees"], d["_id"]))
        f.write(resp("ZADD", "cinema:classement:categorie:%s" % d["categorie"], d["places_confirmees"], d["_id"]))
        f.write(resp("HSET", "cinema:seance:%d" % d["_id"], "libelle", d["libelle"], "site", d["site"]["ville"],
                     "capacite", d["capacite"], "places", d["places_confirmees"], "debut", d["debut"]["$date"][:16]))
print("%d seances converties en commandes Redis" % len(docs))
EOF

LUA_RESERVER="local reste = tonumber(redis.call('GET', KEYS[1]) or '0')
local n = tonumber(ARGV[1])
if reste >= n then
  redis.call('DECRBY', KEYS[1], n)
  redis.call('INCR', KEYS[2])
  return 1
end
redis.call('INCR', KEYS[3])
return 0"
LUA_PURGE="local n = 0
for _, k in ipairs(redis.call('KEYS', ARGV[1])) do redis.call('DEL', k); n = n + 1 end
return n"

{
echo "################ 0. Serveur ################"
rc INFO server | grep -E "^(redis_version|redis_mode|os):" | tr -d '\r'
echo "cles du projet supprimees avant la demonstration : $(rc EVAL "$LUA_PURGE" 0 'cinema:*')"

echo
echo "################ 1. Chargement en masse (redis-cli --pipe) ################"
rc --pipe < "$CMD" | tr -d '\r' | tail -2
echo "cles creees : $(rc EVAL "return #redis.call('KEYS', ARGV[1])" 0 'cinema:*')"

echo
echo "################ 2. Classements (ensembles tries) ################"
for s in 2:Nancy 3:Metz 4:Reims; do
  id=${s%%:*}; ville=${s##*:}
  echo "-- $ville : 5 seances les plus vendues (id, places)"
  rc ZREVRANGE "cinema:classement:site:$id" 0 4 WITHSCORES | paste - - | tr -d '\r'
done
echo "-- avant-premieres, toutes villes : 3 premieres"
for id in $(rc ZREVRANGE "cinema:classement:categorie:avant-première" 0 2 | tr -d '\r'); do
  echo "$id $(rc HMGET "cinema:seance:$id" site debut places capacite | tr -d '\r' | paste -s -d' ')"
done
echo "-- rang de la seance $SEANCE dans sa ville : $(rc ZREVRANK "cinema:classement:site:$(rc HGET "cinema:seance:$SEANCE" site | tr -d '\r' | sed 's/Nancy/2/;s/Metz/3/;s/Reims/4/')" "$SEANCE" | tr -d '\r')"

echo
echo "################ 3. Pic des avant-premieres : compteur atomique (script Lua) ################"
SHA=$(rc SCRIPT LOAD "$LUA_RESERVER" | tr -d '\r')
K1="cinema:places:seance:$SEANCE"; K2="cinema:acceptes:seance:$SEANCE"; K3="cinema:refuses:seance:$SEANCE"
rc SET "$K1" "$PLACES" > /dev/null
rc DEL "$K2" "$K3" > /dev/null
echo "seance $SEANCE : $PLACES places mises en vente ; $TENTATIVES demandes d'une place envoyees par $CLIENTS clients en parallele"
rb -n "$TENTATIVES" -c "$CLIENTS" -q EVALSHA "$SHA" 3 "$K1" "$K2" "$K3" 1 | tr '\r' '\n' | grep -E "requests per second" | tail -1 || true
echo "places restantes : $(rc GET "$K1" | tr -d '\r')"
echo "demandes acceptees : $(rc GET "$K2" | tr -d '\r')"
echo "demandes refusees : $(rc GET "$K3" | tr -d '\r')"
echo "une demande de plus : $(rc EVALSHA "$SHA" 3 "$K1" "$K2" "$K3" 1 | tr -d '\r') (0 = refusee, la seance est complete)"

echo
echo "################ 4. Comparaison : lecture puis ecriture sans atomicite ################"
rc SET "$K1" 1 > /dev/null
A=$(rc GET "$K1" | tr -d '\r'); B=$(rc GET "$K1" | tr -d '\r')
echo "deux clients lisent la derniere place : client A voit $A, client B voit $B"
[ "$A" -ge 1 ] && rc DECR "$K1" > /dev/null
[ "$B" -ge 1 ] && rc DECR "$K1" > /dev/null
echo "apres leurs deux DECR : places = $(rc GET "$K1" | tr -d '\r') (sur-reservation : c'est pourquoi le test et la decrementation sont dans le meme script Lua)"

echo
echo "################ 5. Duree de vie : le compteur disparait apres la seance ################"
rc SET "$K1" 0 > /dev/null
rc EXPIRE "$K1" 7200 > /dev/null
echo "TTL du compteur de la seance $SEANCE : $(rc TTL "$K1" | tr -d '\r') s"
rc SET cinema:demo:ttl 1 EX 1 > /dev/null
sleep 2
echo "cle de demonstration posee avec EX 1, relue 2 s plus tard : existe = $(rc EXISTS cinema:demo:ttl | tr -d '\r')"

echo
echo "################ 6. Minimisation : aucune donnee personnelle ################"
echo "familles de cles : $(rc --scan --pattern 'cinema:*' | tr -d '\r' | cut -d: -f2 | sort | uniq -c | tr -s ' ' | paste -s -d',')"
echo "cles contenant spectateur ou email : $(rc --scan --pattern 'cinema:*' | grep -c -i -E 'spectateur|email' || true)"
echo "memoire utilisee : $(rc INFO memory | grep '^used_memory_human' | tr -d '\r')"
} 2>&1 | tee "$OUT"
