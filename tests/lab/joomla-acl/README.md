# Joomla API permissions lab

Can a user who is **not** a Super User publish with Grafida, and what do they have to be given? Joomla
has changed the answer twice:

* since 5.4.8 / 6.1.3 every API create, edit and delete needs **Access Administration Interface**
  (`core.manage`) on the component;
* since 5.4.11 / 6.2.1 every non-public request, **reads included**, needs **Access Web Services**
  (`core.api`) on the component it routes to, and `core.manage` is no longer asked (gh-94).

This lab measures what that means on a real site instead of reasoning about it from the source. It
picks the permission by looking for the feature in the downloaded release
(`ApiApplication::getActiveRoute()`), not by version number; "the API permission" below is whichever
applies. Pass full versions to test both sides of a change:

```bash
./run.sh 5.4.10 5.4.11 6.1.4 6.2.0 6.2.1
```

```bash
./run.sh 5.4 6.1 6.2        # newest stable release of each, one after the other
./run.sh --keep 6.2         # leave the last site running at http://127.0.0.1:18620
```

With `--matrix --parallel=N` the versions run **at the same time**, each in a slot of its own on the remote
host: its own staging tree, Compose project and port. `--parallel` needs a remote host; locally the versions run
one after the other, as usual.

```bash
./run.sh --matrix --parallel=3 5.4 6.1 6.2
```

Without versions on the command line, a matrix run tests the versions in [matrix.env](matrix.env) — the ones the lab
is about. A plain run tests the newest stable release only.

The matrix may be the default: the Phing properties `e2e.matrix` and `e2e.matrix.parallel` say so, and then
`phing test` runs the whole matrix, in parallel, on the E2E host, without saying so on the command line. See
"Remote host" below and the shared buildfiles README ("The matrix by default").

Exit status 0 means every check matched its expectation. A `FAIL` line means a Joomla release changed
behaviour Grafida or its documentation relies on — read it before changing the expectation. `NOTE`
lines are recorded, not judged.

With `--keep`, the Super User is `admin` / `Lab-Admin-Passw0rd!` and every test user's password is
`Lab-User-Passw0rd!`. Tear down with `docker compose -f docker-compose.yml down -v && rm -rf www`.

## Remote host

The lab can run on another machine over SSH instead: `./run.sh --host=HOST 6.2`, `E2E_DOCKER_HOST` in the environment,
or `e2e.docker.host` in your `build.properties`. `--host=local` forces this machine. Every run on the host gets its own
slot (staging tree, Compose project and port), so any number can run at once. `HTTP_PORT` applies to local runs only;
`PHP_VERSION`, `APACHE_VERSION` and `MARIADB_VERSION` are passed on. The host downloads Joomla itself.

With `--keep`, the run prints the remote port and the `ssh -L` command to reach the site. The lab has no `--down`
option: to take a kept remote stack down, run the lab again without `--keep` (add `--slot=N` if you keep several). That
re-provisions that slot, runs the checks and removes the stack. Interrupting a run tears its stack down, `--keep` or
not. Details and host requirements: "Remote E2E hosts" in the `akeeba/buildfiles` README.

## The groups

Grafida supports Super Users and other **back-end** accounts only, so both lab users are Managers.

| Group | Parent | Permissions | User |
|---|---|---|---|
| Lab API Login Only | Public | Web Services Login (Global Configuration) only | `base` (also Manager) |
| API Access (Backend Users) | Public | **The documented recipe**: Web Services Login and, where it exists, Access Web Services, both in Global Configuration (+ Edit Custom Field Value on Articles, granted mid-run) | `manager` (also Manager) |

Every group is added to the *User – Joomla API Token* plugin's allowed groups. Permissions are written
straight into `#__assets` by `lib/acl.php`, tokens minted by `lib/token.php`; neither needs a browser.

## What it found

On every release tested (5.4.10, 5.4.11, 6.1.4, 6.2.1):

- **The documented recipe works**: every read Grafida makes besides `config/application` (which needs
  `core.admin`) answers 200, and the Manager creates, publishes and edits articles, including other
  people's, and uploads, overwrites and deletes images. A bad token answers 401.
- **Custom field values are dropped silently** without *Edit Custom Field Value* on Articles, which a
  default Manager does not have. The recipe grants it.
- A Manager refused Edit State gets a bare HTTP 500 editing an article that was ever published,
  unless the PATCH carries `publish_up` / `publish_down` as null.
- Every user, Super User included, must send a new tag with `parent_id` ("Invalid field: Parent")
  and, on a strict-SQL-mode database, with `description`.

Before 5.4.11 / 6.2.1:

- Web Services Login alone is enough to read. Writes also need Access Administration Interface
  (`core.manage`) on the component.
- A default Manager has it on Articles and Media but **not on Tags**, so cannot create a tag.

From 5.4.11 / 6.2.1:

- Reads need `core.api` on the routed component; Web Services Login alone reads nothing.
- The Manager can create tags.
