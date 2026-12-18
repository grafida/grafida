#!/usr/bin/env bash
#
# Grafida — Joomla content editing, untethered.
#
# @copyright Copyright (c) 2026 Nicholas K. Dionysopoulos
# @license   GNU General Public License version 3, or later
#
# Joomla API permissions lab: what can a back-end user who is NOT a Super User do to a real Joomla site through the API
# Grafida uses? See README.md for the questions it answers and how to read the output.
#
# Usage:
#   ./run.sh [--keep] [--host=HOST] [VERSION ...]
#
#   VERSION   A Joomla release or prefix: 6.2, 6.1, 5.4, 6.2.0 … (default: 6.2). A prefix resolves to
#             the newest stable release on GitHub. Several versions run one after the other.
#   --keep    Leave the last version's stack running at http://127.0.0.1:$HTTP_PORT for poking at.
#   --host    Run everything on HOST over SSH, or "local" (default: see README.md "Remote host").
#   --slot    With a remote host: the number of the slot to use again.
#   --matrix   Treat the versions as a matrix: they run one after the other, or, with --parallel, at
#              the same time, each in a slot of its own. The matrix may be the default: the Phing properties
#              e2e.matrix and e2e.matrix.parallel say so (see README.md "Remote host").
#   --parallel N
#              With --matrix, run up to N versions at the same time, each in a slot of its own. Needs a
#              remote host; see README.md "Remote host".
#
# Environment: HTTP_PORT (18620), PHP_VERSION (8.4), APACHE_VERSION (2.4), MARIADB_VERSION (11).
#
# Requires docker, curl, jq, unzip and the akeeba/buildfiles checkout at ../buildfiles.
# Exit status: 0 when every check matched its expectation, 1 otherwise.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"

log() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31mERROR: %s\033[0m\n' "$*" >&2; exit 2; }

# Local or remote host. In remote mode everything below runs on that host instead, and e2e_remote exits with its status;
# see "Remote E2E hosts" in ../buildfiles/README.md. This comes before anything which needs Docker or sets a trap.
E2E_REMOTE_SH="${REPO_ROOT}/../buildfiles/docker/e2e/remote.sh"
# A nested linked worktree has no ../buildfiles of its own: use the one next to the main repository.
[ -f "${E2E_REMOTE_SH}" ] || E2E_REMOTE_SH="$(dirname "$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir)")/../buildfiles/docker/e2e/remote.sh"
[ -f "${E2E_REMOTE_SH}" ] || die "buildfiles not found. Check out akeeba/buildfiles next to this repository."
. "${E2E_REMOTE_SH}"

E2E_HARNESS_DIR="${HERE}"
E2E_PORTS=(HTTP_PORT)
E2E_KEEP_FLAGS=(--keep)
# There is no --down: a run without --keep reuses the kept slot and removes its stack when it ends
E2E_DOWN_HINT="run the lab again with the same --host and without --keep (add --slot=N if you keep several slots); it re-runs the checks, then removes the stack"
E2E_ENV=(HTTP_PORT PHP_VERSION APACHE_VERSION MARIADB_VERSION)

# The arguments, read before the run starts: the client needs the matrix entries before it hands
# the run over to the host.
KEEP=0
MATRIX=0
PARALLEL=1
VERSIONS=()
RUN_ARGS=()

while [ $# -gt 0 ]; do
	case "$1" in
		--keep)           KEEP=1; RUN_ARGS+=("$1"); shift ;;
		--matrix)         MATRIX=1; RUN_ARGS+=("$1"); shift ;;
		--parallel)       [ $# -ge 2 ] || die "--parallel needs a number."; PARALLEL="$2"; RUN_ARGS+=("$1" "$2"); shift 2 ;;
		--parallel=*)     PARALLEL="${1#*=}"; RUN_ARGS+=("$1"); shift ;;
		--host|--slot)    [ $# -ge 2 ] || die "$1 requires a value"; RUN_ARGS+=("$1" "$2"); shift 2 ;;
		--host=*|--slot=*) RUN_ARGS+=("$1"); shift ;;
		-h|--help)        sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*)                VERSIONS+=("$1"); shift ;;
	esac
done

# The matrix may be the default: the Phing properties say so (e2e.matrix, e2e.matrix.parallel). The client reads the
# same values; the lab needs them here, to know whether the versions are the run's arguments (one run) or the matrix's
# entries (one per entry).
LAB_MAIN="$(e2e_main_repo "${REPO_ROOT}")" || die "Could not find the repository."

e2e_resolve E2E_MATRIX e2e.matrix "" "${E2E_CONFIG_FILE:-}" "${REPO_ROOT}" "${LAB_MAIN}"
if [ -n "${E2E_VALUE}" ] && [ "${E2E_VALUE}" = "1" ] && [ "${MATRIX}" -eq 0 ]; then
	MATRIX=1
	RUN_ARGS+=("--matrix")
fi

e2e_resolve E2E_MATRIX_PARALLEL e2e.matrix.parallel "" "${E2E_CONFIG_FILE:-}" "${REPO_ROOT}" "${LAB_MAIN}"
if [ "${MATRIX}" -eq 1 ] && [ "${PARALLEL}" -eq 1 ] && [ -n "${E2E_VALUE}" ] && [ "${E2E_VALUE}" != "1" ]; then
	PARALLEL="${E2E_VALUE}"
	RUN_ARGS+=("--parallel=${PARALLEL}")
fi

# The versions the matrix tests: the ones named on the command line, or the ones in matrix.env: the versions the lab
# is about. They are the matrix's entries: the client gives each of them a slot of its own.
E2E_MATRIX_ARGS=()
if [ "${#VERSIONS[@]}" -gt 0 ]; then
	E2E_MATRIX_ARGS=("${VERSIONS[@]}")
else
	# The list is read in a subshell: the file's variables must not leak into this run.
	while IFS= read -r version; do
		[ -n "${version}" ] || continue
		E2E_MATRIX_ARGS+=("${version}")
	done < <(
		(
			. "${HERE}/matrix.env"
			for version in ${VERSIONS_MATRIX:-}; do
				echo "${version}"
			done
		)
	)
fi

# Without versions on the command line, a plain run tests the newest stable release.
[ "${#VERSIONS[@]}" -eq 0 ] && VERSIONS=(6.2)

if [ "${PARALLEL}" -gt 1 ] && [ "${MATRIX}" -eq 1 ]; then
	# The versions are the matrix entries: the client passes each of them to the entry which tests it. The other
	# arguments are the run's.
	e2e_remote "${BASH_SOURCE[0]}" ${RUN_ARGS[@]+"${RUN_ARGS[@]}"}
else
	# The versions are the run's arguments.
	e2e_remote "${BASH_SOURCE[0]}" ${RUN_ARGS[@]+"${RUN_ARGS[@]}"} ${VERSIONS[@]+"${VERSIONS[@]}"}
fi
# On a remote E2E host: this run's own port, whatever the environment says.
e2e_apply_overrides

E2E_IMAGES="${REPO_ROOT}/../buildfiles/docker/e2e/images.sh"
INBOX="${HERE}/inbox"
WWW="${HERE}/www"

export HTTP_PORT="${HTTP_PORT:-18620}"
export PHP_VERSION="${PHP_VERSION:-8.4}"
export APACHE_VERSION="${APACHE_VERSION:-2.4}"
export MARIADB_VERSION="${MARIADB_VERSION:-11}"

SITE="http://127.0.0.1:${HTTP_PORT}"
API="${SITE}/api/index.php/v1"
ADMIN_PASSWORD='Lab-Admin-Passw0rd!'
USER_PASSWORD='Lab-User-Passw0rd!'

DC() { docker compose -f "${HERE}/docker-compose.yml" "$@"; }
php_cli() { DC exec -T -w /var/www/html php php "$@"; }
sql() { DC exec -T db mariadb -ulab -plab lab -N -e "$1"; }
acl() { php_cli /dev/stdin "$@" < "${HERE}/lib/acl.php"; }
mint_token() { php_cli /dev/stdin "$1" < "${HERE}/lib/token.php"; }

teardown() {
	DC down -v --remove-orphans >/dev/null 2>&1 || true
	rm -rf "${WWW}"
}

on_exit() {
	if [ "${KEEP}" -eq 1 ] && [ -d "${WWW}" ]; then
		log "Leaving the stack running at ${SITE} (admin / ${ADMIN_PASSWORD})."
		# On a remote E2E host the launching script says how to reach the stack.
		[ "${E2E_AGENT:-}" = "1" ] \
			|| echo "Tear it down with: docker compose -f ${HERE}/docker-compose.yml down -v && rm -rf ${WWW}"
	else
		teardown
	fi
}
trap on_exit EXIT
# Ctrl-C and kill: tear the stack down, --keep or not
trap 'KEEP=0; exit 130' INT
trap 'KEEP=0; exit 143' TERM

for tool in docker curl jq unzip; do
	command -v "${tool}" >/dev/null 2>&1 || die "${tool} is required."
done

# ---------------------------------------------------------------------------------------------------
# Joomla acquisition
# ---------------------------------------------------------------------------------------------------

# Newest stable GitHub release matching a prefix ("6.2" → "6.2.0"; "6.2.0" → itself).
resolve_version() {
	local prefix="$1"
	curl -fsSL "https://api.github.com/repos/joomla/joomla-cms/releases?per_page=100" \
		| jq -r --arg p "${prefix}" '[.[] | select(.prerelease | not) | .tag_name
			| select(. == $p or startswith($p + "."))] | first // empty'
}

fetch_joomla() {
	local version="$1" zip="${INBOX}/Joomla_${1}-Stable-Full_Package.zip"
	mkdir -p "${INBOX}"
	if [ ! -f "${zip}" ]; then
		curl -fsSL -o "${zip}.part" \
			"https://github.com/joomla/joomla-cms/releases/download/${version}/Joomla_${version}-Stable-Full_Package.zip" \
			|| die "Could not download Joomla ${version}."
		mv "${zip}.part" "${zip}"
	fi
	echo "${zip}"
}

# ---------------------------------------------------------------------------------------------------
# HTTP helpers. api() leaves the status in CODE and the body in BODY.
# ---------------------------------------------------------------------------------------------------

CODE=""
BODY=""
api() {
	local token="$1" method="$2" path="$3" data="${4:-}" out
	local -a args=(-s -w '\n%{http_code}' -X "${method}" -H "X-Joomla-Token: ${token}"
		-H 'Accept: application/vnd.api+json')
	[ -n "${data}" ] && args+=(-H 'Content-Type: application/json' --data "${data}")
	out="$(curl "${args[@]}" "${API}/${path}")"
	CODE="$(printf '%s' "${out}" | tail -n1)"
	BODY="$(printf '%s' "${out}" | sed '$d')"
}

# A field of the last response, e.g. jget '.data.attributes.state'.
jget() { printf '%s' "${BODY}" | jq -r "$1" 2>/dev/null || true; }

# First error title/detail of the last response, trimmed to the message.
jerr() { jget '.errors[0].detail // .errors[0].title // empty' | sed 's# in /var/www.*##' | head -c 160; }

# Logs into /administrator with a password; sets LOGIN to "in" or "out" and ADMIN_JAR to the session.
# Not called through $(…): a subshell would lose ADMIN_JAR.
LOGIN=""
ADMIN_JAR=""
admin_login() {
	local username="$1" jar page tok home attempt

	# The back-end login is a form POST whose CSRF token comes from the login page. When several
	# labs run at once on one host, a single attempt can come back without that token, or the POST
	# can be refused: the check then fails although nothing is wrong with the site. The lab measures
	# what a Manager can do, not how reliable the network is, so the login is retried.
	for attempt in 1 2 3; do
		jar="$(mktemp)"
		page="$(curl -s -c "${jar}" -b "${jar}" "${SITE}/administrator/index.php")"
		tok="$(printf '%s' "${page}" | grep -oE 'name="[0-9a-f]{32}" value="1"' | head -1 | cut -d'"' -f2)"

		if [ -n "${tok}" ]; then
			curl -s -c "${jar}" -b "${jar}" -o /dev/null "${SITE}/administrator/index.php" \
				--data-urlencode "username=${username}" --data-urlencode "passwd=${USER_PASSWORD}" \
				-d "option=com_login&task=login&return=aW5kZXgucGhw&${tok}=1"
			home="$(curl -s -c "${jar}" -b "${jar}" "${SITE}/administrator/index.php")"

			if printf '%s' "${home}" | grep -q 'task=logout'; then
				ADMIN_JAR="${jar}"
				LOGIN=in
				return 0
			fi
		fi

		rm -f "${jar}"
	done

	ADMIN_JAR=""
	LOGIN=out
}

# ---------------------------------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------------------------------

PASS=0
FAIL=0
FAILED=()
# check "<description>" "<expected>" "<actual>"
check() {
	if [ "$2" = "$3" ]; then
		PASS=$((PASS + 1)); printf '  \033[32mPASS\033[0m  %-78s %s\n' "$1" "$3"
	else
		FAIL=$((FAIL + 1)); FAILED+=("${JOOMLA}: $1 (expected $2, got $3)")
		printf '  \033[31mFAIL\033[0m  %-78s expected %s, got %s\n' "$1" "$2" "$3"
	fi
}
# note "<description>" "<value>": recorded, not judged.
note() { printf '  \033[36mNOTE\033[0m  %-78s %s\n' "$1" "$2"; }

PNG='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='

article_json() { # title alias catid state [extra-json-members]
	printf '{"title":"%s","alias":"%s","catid":%s,"access":1,"state":%s,"language":"*","introtext":"<p>Intro</p>","fulltext":"","created_by_alias":""%s}' \
		"$1" "$2" "$3" "$4" "${5:+,$5}"
}

run_version() {
	local requested="$1"
	JOOMLA="$(resolve_version "${requested}")"
	[ -n "${JOOMLA}" ] || die "No stable Joomla release matches '${requested}'."

	log "Joomla ${JOOMLA}: provisioning"
	local zip; zip="$(fetch_joomla "${JOOMLA}")"
	teardown
	mkdir -p "${WWW}"
	unzip -q -o "${zip}" -d "${WWW}"

	# Which permission gates the API? Joomla 5.4.11+ and 6.2.1+ have "Access Web Services" (core.api),
	# checked for every non-public request, reads included. Detected by the feature, not the version number
	# (6.0.x and 6.1.x never got it). Before that it is "Access Administration Interface" (core.manage),
	# checked on writes only.
	local HAS_API=0 GATE=core.manage
	if grep -q 'function getActiveRoute' "${WWW}/libraries/src/Application/ApiApplication.php"; then
		HAS_API=1 GATE=core.api
	fi
	log "Joomla ${JOOMLA}: the API is gated by ${GATE}"

	if [ -x "${E2E_IMAGES}" ]; then
		"${E2E_IMAGES}" ensure php "${PHP_VERSION}" >/dev/null
		"${E2E_IMAGES}" ensure web "${APACHE_VERSION}" >/dev/null
	fi
	DC up -d --wait >/dev/null 2>&1 || DC up -d >/dev/null

	php_cli installation/joomla.php install --site-name "ACL Lab" --admin-user "Super User" \
		--admin-username admin --admin-password "${ADMIN_PASSWORD}" --admin-email admin@example.com \
		--db-type mysqli --db-host db --db-user lab --db-pass lab --db-name lab --db-prefix jos_ \
		--db-encryption 0 --public-folder "" >/dev/null
	rm -rf "${WWW}/installation"

	local ADMIN_ID ADMIN
	ADMIN_ID="$(sql "SELECT id FROM jos_users WHERE username = 'admin'")"
	ADMIN="$(mint_token "${ADMIN_ID}")"

	# Both lab users are Managers: Grafida supports back-end accounts only.
	#   base     Manager + "Lab API Login Only": Web Services Login and nothing else
	#   manager  Manager + the group docs/Custom-API-Access.md documents, laid out the way it documents
	#            it: a child of Public with Web Services Login and, where it exists, Access Web
	#            Services, both in Global Configuration. Its third permission, Edit Custom Field Value
	#            on Articles, is granted mid-run, to measure what happens without it
	local BASE RECIPE g
	for g in "Lab API Login Only" "API Access (Backend Users)"; do
		api "${ADMIN}" POST users/groups "{\"title\":\"${g}\",\"parent_id\":1}"
		[ "${CODE}" = 200 ] || die "Could not create group ${g}: $(jerr)"
	done
	BASE="$(sql "SELECT id FROM jos_usergroups WHERE title = 'Lab API Login Only'")"
	RECIPE="$(sql "SELECT id FROM jos_usergroups WHERE title = 'API Access (Backend Users)'")"

	local u
	for u in "base:Manager,Lab API Login Only" "manager:Manager,API Access (Backend Users)"; do
		php_cli cli/joomla.php user:add -n --username "${u%%:*}" --name "${u%%:*}" \
			--password "${USER_PASSWORD}" --email "${u%%:*}@example.com" --usergroup "${u#*:}" >/dev/null
	done

	for g in "${BASE}" "${RECIPE}"; do acl root.1 core.login.api "${g}" 1; done
	[ "${HAS_API}" -eq 1 ] && acl root.1 core.api "${RECIPE}" 1
	sql "UPDATE jos_extensions SET params = JSON_SET(IF(params = '' OR params IS NULL, '{}', params),
		'\$.allowedUserGroups', JSON_ARRAY('8','${BASE}','${RECIPE}'))
		WHERE type = 'plugin' AND folder = 'user' AND element = 'token'"

	local T_BASE T_M
	T_BASE="$(mint_token "$(sql "SELECT id FROM jos_users WHERE username = 'base'")")"
	T_M="$(mint_token "$(sql "SELECT id FROM jos_users WHERE username = 'manager'")")"

	# Fixtures owned by the Super User: a published article, a second category, a text custom field.
	api "${ADMIN}" POST content/articles "$(article_json 'Admin article' admin-article 2 1)"
	local FOREIGN; FOREIGN="$(jget '.data.id')"
	api "${ADMIN}" POST content/categories '{"title":"Admin Cat","extension":"com_content","parent_id":1,"published":1,"language":"*","description":""}'
	local CAT2; CAT2="$(jget '.data.id')"
	api "${ADMIN}" POST fields/content/articles '{"title":"Subtitle","name":"subtitle","label":"Subtitle","type":"text","context":"com_content.article","state":1,"language":"*","description":"","default_value":"","group_id":0,"assigned_cat_ids":[],"params":{"hint":""},"fieldparams":{"filter":""},"note":""}'
	local FIELD; FIELD="$(jget '.data.id')"
	[ -n "${FOREIGN}" ] && [ -n "${CAT2}" ] && [ -n "${FIELD}" ] || die "Could not create the Super User fixtures."

	# Every read Grafida makes, besides config/application
	local p
	local READS=(content/articles 'content/categories?page%5Blimit%5D=1' tags users/levels
		languages/content fields/content/articles "fields/content/articles/${FIELD}" media/adapters
		'media/files/local-images:/' templates/styles/site)

	log "Joomla ${JOOMLA}: a Manager with Web Services Login only"
	api "${T_BASE}" GET content/articles
	check "read articles" "$([ "${HAS_API}" -eq 1 ] && echo 403 || echo 200)" "${CODE}"
	api "not-a-token" GET content/articles
	check "guard: a bad token is 401, so the 403s here are permission refusals" 401 "${CODE}"

	log "Joomla ${JOOMLA}: the documented recipe — Manager + API Access (Backend Users)"
	for p in "${READS[@]}"; do
		api "${T_M}" GET "${p}"; check "read ${p%%\?*}" 200 "${CODE}"
	done
	api "${T_M}" GET 'config/application?page%5Boffset%5D=0&page%5Blimit%5D=20'
	check "read config/application (needs core.admin)" 403 "${CODE}"

	api "${T_M}" POST content/articles "$(article_json 'Own draft' own-draft 2 0)"
	check "create an article" 200 "${CODE}"
	local OWN; OWN="$(jget '.data.id')"
	api "${T_M}" PATCH "content/articles/${OWN}" '{"introtext":"<p>Edited</p>","fulltext":""}'
	check "edit own unpublished article" 200 "${CODE}"
	api "${T_M}" POST content/articles "$(article_json 'Asked to publish' asked-to-publish 2 1)"
	check "create with state=1: request succeeds" 200 "${CODE}"
	check "create with state=1: saved published" 1 "$(jget '.data.attributes.state')"
	api "${T_M}" PATCH "content/articles/${FOREIGN}" '{"introtext":"<p>Edited by the Manager</p>","fulltext":""}'
	check "edit someone else's article" 200 "${CODE}"

	api "${T_M}" POST media/files "{\"path\":\"local-images:/grafida/a.png\",\"content\":\"${PNG}\"}"
	check "upload an image" 200 "${CODE}"
	api "${T_M}" PATCH "media/files/local-images:/grafida/a.png" "{\"path\":\"local-images:/grafida/a.png\",\"content\":\"${PNG}\",\"override\":true}"
	check "overwrite own upload (image editor save)" 200 "${CODE}"
	api "${T_M}" DELETE "media/files/local-images:/grafida/a.png"
	check "delete own upload" 204 "${CODE}"

	api "${T_M}" POST tags '{"title":"tag-a-grafida-payload","published":1,"language":"*"}'
	note "create a tag with the pre-fix Grafida payload (no parent_id)" "${CODE}"
	note "  … error" "$(jerr)"
	api "${T_M}" POST tags '{"title":"tag-a","parent_id":1,"description":"","published":1,"language":"*"}'
	# Before core.api, a write needs core.manage on the component, which a Manager lacks on com_tags
	check "create a tag with parent_id + description" "$([ "${HAS_API}" -eq 1 ] && echo 200 || echo 403)" "${CODE}"

	api "${T_M}" PATCH "content/articles/${OWN}" '{"introtext":"<p>With field</p>","fulltext":"","com_fields":{"subtitle":"value-1"}}'
	check "custom field value on default Manager permissions: request" 200 "${CODE}"
	check "  … value silently dropped" "" "$(sql "SELECT value FROM jos_fields_values WHERE field_id = ${FIELD} AND item_id = '${OWN}'")"
	acl com_content core.edit.value "${RECIPE}" 1
	api "${T_M}" PATCH "content/articles/${OWN}" '{"introtext":"<p>With field</p>","fulltext":"","com_fields":{"subtitle":"value-2"}}'
	check "custom field value with Edit Custom Field Value on Articles" value-2 "$(sql "SELECT value FROM jos_fields_values WHERE field_id = ${FIELD} AND item_id = '${OWN}'")"

	# A back-end user may be refused Edit State, which is the case ApiClient's PATCH retry covers
	log "Joomla ${JOOMLA}: editing an article that has been published, without Edit State"
	api "${ADMIN}" PATCH "content/articles/${OWN}" '{"state":1,"publish_down":"2031-01-01 00:00:00"}'
	acl com_content core.edit.state "${RECIPE}" 0
	local UP DOWN
	UP="$(sql "SELECT publish_up FROM jos_content WHERE id = ${OWN}")"
	DOWN="$(sql "SELECT publish_down FROM jos_content WHERE id = ${OWN}")"
	api "${T_M}" PATCH "content/articles/${OWN}" "$(article_json 'Own draft' own-draft 2 1)"
	check "Grafida-style PATCH (dates omitted, backfilled by Joomla)" 500 "${CODE}"
	note "  … error" "$(jerr)"
	api "${T_M}" PATCH "content/articles/${OWN}" "$(article_json 'Own draft' own-draft 2 1 '"publish_up":null,"publish_down":null')"
	check "same PATCH with publish_up/publish_down null" 200 "${CODE}"
	check "  … publish_up kept" "${UP}" "$(sql "SELECT publish_up FROM jos_content WHERE id = ${OWN}")"
	check "  … publish_down kept" "${DOWN}" "$(sql "SELECT publish_down FROM jos_content WHERE id = ${OWN}")"
	check "  … still published" 1 "$(sql "SELECT state FROM jos_content WHERE id = ${OWN}")"
	acl com_content core.edit.state "${RECIPE}" unset

	api "${ADMIN}" PATCH "content/articles/${FOREIGN}" '{"publish_down":"2032-01-01 00:00:00"}'
	UP="$(sql "SELECT publish_up FROM jos_content WHERE id = ${FOREIGN}")"
	DOWN="$(sql "SELECT publish_down FROM jos_content WHERE id = ${FOREIGN}")"
	api "${ADMIN}" PATCH "content/articles/${FOREIGN}" "$(article_json 'Admin article' admin-article 2 1 '"publish_up":null,"publish_down":null')"
	check "Super User PATCH with null dates" 200 "${CODE}"
	check "  … publish_up kept" "${UP}" "$(sql "SELECT publish_up FROM jos_content WHERE id = ${FOREIGN}")"
	check "  … publish_down kept" "${DOWN}" "$(sql "SELECT publish_down FROM jos_content WHERE id = ${FOREIGN}")"

	log "Joomla ${JOOMLA}: back-end login"
	admin_login manager; check "the Manager is a back-end user" in "${LOGIN}"
}

# A matrix run tests the versions of the matrix; a plain run the ones it was given.
RUN_VERSIONS=("${VERSIONS[@]}")
if [ "${MATRIX}" -eq 1 ] && [ "${#E2E_MATRIX_ARGS[@]}" -gt 0 ]; then
	RUN_VERSIONS=("${E2E_MATRIX_ARGS[@]}")
fi

for v in "${RUN_VERSIONS[@]}"; do
	run_version "${v}"
done

log "Summary: ${PASS} passed, ${FAIL} failed"
for f in "${FAILED[@]+"${FAILED[@]}"}"; do echo "  - ${f}"; done
[ "${FAIL}" -eq 0 ]
