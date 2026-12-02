# LDAP Account Manager

**Manage LDAP users, groups and directory entries in a browser.**

[LDAP Account Manager] (LAM) provides a web interface for an LDAP directory, including [mwaeckerlin/openldap]. These images package the current LAM release with [mwaeckerlin/php-fpm] and [mwaeckerlin/nginx]. Both services run without a shell as an unprivileged user, and operators can supply configuration through environment variables.

[Usage](#usage) covers signing in. [Administration](#administration) covers installation and settings. [Operation](#operation) covers the upgrade from the old image. [Development](#development) describes building and testing.


## Usage

Open the address of the `lam-proxy` container, `http://localhost:8080/` in the example below. The start page leads to the LAM login; choose the administrator of your directory and log in with its LDAP password. The main configuration and the server profiles are behind *LAM configuration* on the login page; both are protected with the password set in `LAM_PASSWORD`.


## Administration

The `Dockerfile` builds two services:

- `mwaeckerlin/lam:nginx` serves the static files and forwards PHP requests to the php-fpm container.
- `mwaeckerlin/lam:php-fpm` runs LAM and keeps its configuration volumes. The base image includes the `gettext` PHP module LAM requires.

### Configuration

On an empty volume, the image creates `config.cfg` and the default server profile `lam.conf` from the variables below. Unset variables take their defaults. The variable names and defaults follow the official LAM image.

After each restart, variables with a non-empty value, supplied directly or through `_FILE`, update their settings in the existing files. Unset variables preserve changes made through LAM's configuration pages. `LDAP_DOMAIN` and `LDAP_BASE_DN` also update the derived administrator and suffixes when `LDAP_USER`, `LDAP_USERS_DN` or `LDAP_GROUPS_DN` are unset. The profile to update is the default named in `config.cfg`.

- `LAM_PASSWORD`: password of the main configuration and of the server profile, required on the first start, no default; stored only as a salted hash, which is replaced only when the password no longer matches it
- `LAM_PASSWORD_FILE`: a file that holds `LAM_PASSWORD`, for Docker secrets
- `LDAP_SERVER`: address of the LDAP server, several separated by spaces, each starting with `ldap://` or `ldaps://`, default `ldap://ldap:389`
- `LDAP_DOMAIN`: domain of the directory, default `my-domain.com`
- `LDAP_BASE_DN`: base of the directory, default derived from `LDAP_DOMAIN`: `dc=my-domain,dc=com`
- `LDAP_USERS_DN`: where users are kept, default `LDAP_BASE_DN`
- `LDAP_GROUPS_DN`: where groups are kept, default `LDAP_BASE_DN`
- `LDAP_USER`: the administrator offered on the login page, default `cn=admin,` plus `LDAP_BASE_DN`; `LDAP_USER_FILE` reads it from a file
- `LAM_LANG`: language of the interface, default `en_US`, for example `de_DE`
- `LAM_CONFIGURATION_DATABASE`: where LAM keeps its configuration, `files` (default) or `mysql`
- `LAM_CONFIGURATION_HOST`, `LAM_CONFIGURATION_PORT`, `LAM_CONFIGURATION_DATABASE_NAME`, `LAM_CONFIGURATION_USER`: the database for `mysql`, empty by default; the port is a number from 1 to 65535
- `LAM_CONFIGURATION_PASSWORD`: password of that database, no default; `LAM_CONFIGURATION_PASSWORD_FILE` reads it from a file
- `LAM_SKIP_PRECONFIGURE`: `true` skips creating and updating the main configuration and server profile from environment variables, for configuration files you provide yourself; missing release-default files are still restored into the data volume; default `false`
- `LAM_DISABLE_TLS_CHECK`: `true` accepts any certificate of the LDAP server, default `false`; see the security trade-offs below

A missing `LAM_PASSWORD` on the first start, an invalid value, or a configuration file in the old text format while a variable is set answers every LAM page with status 503 and names the cause; the container log carries the same line.

The nginx image takes the variables of [mwaeckerlin/nginx]; `PHP_FPM_HOST` names the php-fpm container and defaults to `lam`.


### Volumes

The php-fpm container keeps everything LAM writes in two volumes, at the same paths as the old image:

- `/etc/ldap-account-manager`: the main configuration `config.cfg`
- `/var/lib/ldap-account-manager`: the server profiles, PDF structures and account profiles under `config/`, the sessions under `sess/`, the temporary files under `tmp/`

With the first request after every start, the image copies the files of the LAM release that are missing in `/var/lib/ldap-account-manager` into it and never overwrites a file that exists; an empty volume therefore works in Docker Swarm too. The volumes must be writable for the container user `somebody`; a volume that belongs to another user, such as one of the old image, is handed over with [mwaeckerlin/allow-write-access]. The nginx container needs no volume.


### Ports

The nginx container serves on port `8080`. The example and the development stack publish it on every address of the host, IPv4 and IPv6; `BIND_ADDRESS` limits it to one address, for example `127.0.0.1` for the own machine only, an IPv6 address in brackets such as `[::1]`. `0.0.0.0` opens IPv4 only. The php-fpm container listens on port `9000` for the nginx container only; never publish it.


### Example

```yaml
services:
  lam-proxy:
    image: mwaeckerlin/lam:nginx
    ports:
      - "${BIND_ADDRESS:+${BIND_ADDRESS:-}:}8080:8080"
    networks:
      - frontend

  lam:
    image: mwaeckerlin/lam:php-fpm
    environment:
      LDAP_SERVER: ldap://openldap:389
      LDAP_DOMAIN: example.org
      LAM_PASSWORD_FILE: /run/secrets/lam-password
    secrets:
      - lam-password
    volumes:
      - config:/etc/ldap-account-manager
      - data:/var/lib/ldap-account-manager
    networks:
      - frontend
      - backend

networks:
  frontend:
  backend:

secrets:
  lam-password:
    file: lam-password.txt

volumes:
  config:
  data:
```

The LDAP server joins the network `backend`. A reverse proxy that terminates TLS in front of `lam-proxy` signals it with `X-Forwarded-Proto: https`, which [mwaeckerlin/php-fpm] passes on to LAM.


### Security trade-offs

- **The first start needs a password, and the image ships none.** The official LAM image defaults to the publicly known password `lam`; this image answers 503 until `LAM_PASSWORD` is set, so a forgotten variable never opens the configuration to everybody.
- **`LAM_DISABLE_TLS_CHECK=true` switches off the certificate check** of the LDAP connection (`LDAPTLS_REQCERT=never`): anybody between LAM and the LDAP server can then read the administrator password. Use it only for a test server with a self-signed certificate.
- **Only the static files of LAM reach nginx.** The configuration, the sessions, the temporary files and the PHP sources are not in the nginx image, so nginx answers 404 for them; LAM delivers its temporary files through PHP.
- **The PHP environment is visible to PHP**, as [mwaeckerlin/php-fpm] describes; prefer the `_FILE` variables for passwords.
- **Session upload progress and fatal error backtraces stay off**, locked in the php-fpm pool by [mwaeckerlin/php-fpm] against CVE-2026-109618 and CVE-2026-109619.


### Health check

The php-fpm image reports itself healthy while php-fpm accepts connections on port 9000, checked every 60 seconds after a start period of 600 seconds, as in the old image.


## Operation

### Upgrade from the old image

The old `mwaeckerlin/lam` (last built 2018) ran LAM 4.4 of Ubuntu 14.04 with Apache and PHP 5 in one container. The new images run the latest LAM release on PHP 8.

#### Unchanged

- the volumes `/etc/ldap-account-manager` and `/var/lib/ldap-account-manager`, with the same layout inside
- the variables `CONFIG` and `DATA`, which name these two paths
- LAM at the root path, the start page with the title «LDAP Account Manager»
- missing default files are restored into the volumes on every start, existing ones are never overwritten
- the health check with the same intervals
- the logs go to the container log

#### Changes

- two containers instead of one: `mwaeckerlin/lam:php-fpm` and `mwaeckerlin/lam:nginx`; the tag `latest` is the same image as `mwaeckerlin/lam:nginx` and needs the php-fpm container beside it, so a single container started from `latest` no longer runs LAM on its own
- the port is `8080` instead of `80`, on the nginx container
- the container runs as `somebody` instead of root with Apache as `www-data`: hand the old volumes over with [mwaeckerlin/allow-write-access] before the first start
- the PHP module `imap`, which the old image added for LAM's mailbox module, is gone: LAM changed its IMAP library in 7.1, and PHP 8.4 no longer contains the module
- LAM 9.4 and later read the main configuration and the server profiles only in the JSON format LAM 9.0 introduced; LAM 4.4 wrote the old text format

#### Steps

1. Back up both volumes, for example with `docker run --rm -v <config-volume>:/c:ro -v <data-volume>:/d:ro alpine tar czf - /c /d > lam-backup.tgz`.
2. Convert the configuration with a LAM release between 9.0 and 9.3, which reads the old format and writes the new one on save: start the official image `ldapaccountmanager/lam:9.3` with `LAM_SKIP_PRECONFIGURE=true` on the same two volumes, open *LAM configuration*, save the main configuration, then open and save every server profile. LAM's own upgrade notes list what to check after the jump from 4.4, among them the tree view suffix (7.6), the Unix settings (6.3) and the PDF structures (9.7).
3. Stop it, run [mwaeckerlin/allow-write-access] on the two volumes, then start the new images with the same volumes. The existing configuration is used as it is where no `LAM_*` or `LDAP_*` variable is set; every variable that is set overwrites its setting in the converted files on every start.

Without the conversion, start the new images on new volumes with the variables above and enter the settings of the old server profiles again on the configuration pages.


## Development

```bash
npm run build
npm start
```

Then open http://localhost:8080/. `npm test` runs the docs contract (every feature has a test), the pipeline contract (no npm script of the tests builds an image), the compose contract (every published port takes its address from `BIND_ADDRESS`, on every address while it is unset, and `latest` is built from the nginx stage), the image contract (both images headless), the module contract (php-fpm and the PHP CLI load every module LAM needs), the config contract (no password in the image, the volumes, the health check, session upload progress and fatal error backtraces locked off) and the end-to-end suite under `tests/e2e/`, which starts both images in front of a real OpenLDAP server and logs in through nginx and php-fpm, on fresh volumes, without a password, and on the volumes of an existing installation without and with variables set.

Every build downloads the latest LAM release from LAM's release page on GitHub. The PHP module `gettext` comes with [mwaeckerlin/php-fpm], which carries it in its default set, so it always fits the PHP of the base.

The images are built and published for amd64 and arm64 by the reusable workflow of [mwaeckerlin/scratch].

[FEATURES.md](FEATURES.md) lists the supported behaviour, [TESTS.md](TESTS.md) maps it to tests and [CHANGELOG.md](CHANGELOG.md) records changes. [ARCHITECTURE.md](ARCHITECTURE.md) explains the build, request processing and deployment.


### Internals

php-fpm runs `preconfigure.php` before every request (`auto_prepend_file`); APCu remembers for the lifetime of php-fpm that it has done its work, so it runs once per start. It restores the missing default files, links `config/config.cfg` to `/etc/ldap-account-manager/config.cfg` where the link is missing, writes a missing `config.cfg` and server profile from the samples of the release with the values of the variables, and then writes the variables that are set into the existing files, only where a value differs. A new file is written to a temporary name and linked into place, so two parallel first requests never see half a file and never overwrite each other; an existing file is replaced by renaming the temporary file over it. The image presets none of the configuration variables, because a preset value could not be told from one the operator set; the defaults live in `preconfigure.php`.


[LDAP Account Manager]: https://www.ldap-account-manager.org/ "LDAP Account Manager"
[mwaeckerlin/openldap]: https://github.com/mwaeckerlin/openldap "OpenLDAP server"
[mwaeckerlin/php-fpm]: https://github.com/mwaeckerlin/php-fpm "headless PHP-FPM base image"
[mwaeckerlin/nginx]: https://github.com/mwaeckerlin/nginx "headless nginx base image"
[mwaeckerlin/scratch]: https://github.com/mwaeckerlin/scratch "runtime base and the shared build workflow"
[mwaeckerlin/allow-write-access]: https://github.com/mwaeckerlin/allow-write-access "hands a volume over to the container user"
