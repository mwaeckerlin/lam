- 2026-12-01 **1.7.7**
    - `npm test` no longer builds the product image before its checks, which build their own private test image; the extra build resolved the parent images again and could build the whole image a second time in the pipeline
    - Test cleanup also verifies ownership of idle volumes and networks. Resources without matching ownership are retained and make the test run fail.
    - Test runners use private image tags and ownership-checked stacks, preserve foreign resources and report cleanup failures. Upgrade seeds and the test client use the user read from the image; helper images run without root.
    - Interpreter absence is accepted only on Docker exit `127`; failed probes no longer pass the headless contract.
    - The guide separates signing in, administration, upgrades and development, and clarifies which files are restored when automatic configuration is disabled.

- 2026-11-27 **1.7.6**
    - The PHP module `gettext` comes from `mwaeckerlin/php-fpm`, which carries it in its default set; the build stage that compiled it on `php:fpm-alpine` is gone, because since `php:fpm-alpine` moved to PHP 8.6 on 2026-11-19 the module no longer fitted the PHP 8.5 of the base, the test failed and no image was published, so `mwaeckerlin/lam:nginx` stayed on nginx 1.30.6

- 2026-10-31 **1.7.5**
    - Security: `mwaeckerlin/lam:latest` still served the PHP 5 image of 2019-06-25; it is now built again, as the same image as `mwaeckerlin/lam:nginx`, which needs the php-fpm container beside it
    - `BIND_ADDRESS` limits the published port of the development stack and of the example to one address of the host; without it the port stays on every address, as before
    - An architecture document describes the build, the runtime and the deployment of both images

- 2026-10-22 **1.7.4**
    - The PHP image keeps session upload progress and fatal error backtraces off and locked, as the base image sets them against CVE-2026-109618 and CVE-2026-109619, and the test suite proves it in the image itself

- 2026-10-22 **1.7.3**
    - Every `LAM_*` and `LDAP_*` variable that is set is applied to the existing configuration on every start, so a changed variable takes effect with a restart; variables that are not set leave what was changed on LAM's configuration pages alone
    - A set configuration password replaces the old one on the next start
    - The port of the configuration database must be a number from 1 to 65535

- 2026-10-21 **1.7.2**
    - Every build takes the latest LAM release and the latest `install-php-extensions` instead of fixed versions with fixed checksums

- 2026-10-21 **1.7.1**
    - LDAP Account Manager 9.7 on PHP 8, rebuilt headless in two images: `mwaeckerlin/lam:nginx` serves the static files on port 8080, `mwaeckerlin/lam:php-fpm` runs LAM; no shell, never root, published for amd64 and arm64 and rebuilt every week
    - The first start on an empty volume writes the main configuration and the server profile from environment variables with the names and defaults of the official LAM image; the password is required and stored only as a hash, and can come from a Docker secret
    - The volumes `/etc/ldap-account-manager` and `/var/lib/ldap-account-manager` keep their paths and layout, an existing configuration is used as it is, and missing default files are restored on every start as before
    - The configuration, sessions, temporary files and PHP sources are no longer reachable through the web server
    - The README describes the upgrade from the old image: the conversion of the configuration with LAM 9.3, the new port, the new user of the volumes

- 2018-08-31 **1.7.0**
    - Defaults are restored into existing volumes file by file on every start, without overwriting a file; smaller image

- 2018-03-15 **1.6.0**
    - Health check: the container reports itself unhealthy when the LAM start page no longer answers

- 2018-01-14 **1.5.0**
    - The PHP module imap is installed and enabled, so LAM no longer reports it as missing

- 2018-01-11 **1.4.0**
    - An empty volume, as Docker Swarm creates it, is filled with the default configuration on the first start

- 2017-06-21 **1.3.0**
    - The README links the instructions for setting up OpenLDAP with LAM in Docker

- 2016-11-18 **1.2.0**
    - The configuration in `/etc/ldap-account-manager`, with the master password, is a volume
    - Apache logs go to the container log
    - Built on Ubuntu 14.04, whose LAM release runs on its PHP 5

- 2016-07-29 **1.1.0**
    - A container that was stopped hard starts again

- 2016-03-07 **1.0.0**
    - LDAP Account Manager of Ubuntu with Apache, at the root path on port 80, with the data volume `/var/lib/ldap-account-manager`
