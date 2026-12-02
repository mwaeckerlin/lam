# Tests

Register of all tests, grouped by kind and sorted by the [FEATURES.md](FEATURES.md) number each test covers. `npm test` runs everything; the guard `tests/docs-contract.sh` fails when a feature has no test entry here or when any test carries a skip/xfail marker.

The e2e stack (`tests/e2e/`) runs both images of this project in front of a real OpenLDAP server, built from Alpine's `openldap` package in `tests/e2e/openldap/`, four times: configured from the environment on empty volumes, started without `LAM_PASSWORD`, and twice on volumes that `tests/e2e/seed_upgrade.py` fills with the configuration of an existing installation before the first request, once without and once with variables set.

## End-to-end

- **F1** `tests/e2e/test_lam.py` › test_root_redirects_to_login — the start page carries the title «LDAP Account Manager» and leads to the login page.
- **F1** `tests/e2e/test_lam.py` › test_login_page_rendered_by_php — the login page is executed by php-fpm and offers the administrator.
- **F1** `tests/e2e/test_lam.py` › test_no_missing_php_module_reported — the login page reports no missing PHP extension and no unwritable directory.
- **F1, F2** `tests/e2e/test_lam.py` › test_ldap_login_with_valid_password — a login with the LDAP password of the administrator against the OpenLDAP server opens LAM.
- **F1** `tests/e2e/test_lam.py` › test_ldap_login_with_wrong_password — a wrong password shows the login page again.
- **F2** `tests/e2e/test_lam.py` › test_main_configuration_password_from_environment — `LAM_PASSWORD` opens the main configuration.
- **F2** `tests/e2e/test_lam.py` › test_main_configuration_wrong_password — another password is refused.
- **F2, F4** `tests/e2e/test_lam.py` › test_configuration_written_to_the_volumes — the main configuration in the config volume holds only the hash, the server profile in the data volume holds the server, administrator, language and suffixes from the variables.
- **F3** `tests/e2e/test_lam.py` › test_without_password_answers_503_with_the_cause — without `LAM_PASSWORD` the login page answers 503 and names the variable.
- **F3** `tests/e2e/test_lam.py` › test_static_page_without_password_still_served — the start page still answers 200.
- **F4** `tests/e2e/test_lam.py` › test_existing_installation_keeps_its_configuration — on the volumes of an existing installation without variables the old password opens the main configuration and `config.cfg` is unchanged.
- **F4** `tests/e2e/test_lam.py` › test_existing_installation_keeps_its_ldap_server — without variables the existing server profile keeps its server, language and password instead of the defaults, and the login works.
- **F5** `tests/e2e/test_lam.py` › test_defaults_restored_into_the_empty_volume — sessions, temporary files, templates and samples are restored into the empty data volume, with the link to `config.cfg`.
- **F6** `tests/e2e/test_lam.py` › test_internal_paths_not_served — configuration, sessions, temporary files, libraries, help and translations answer 404.
- **F6** `tests/e2e/test_lam.py` › test_unknown_path_answers_404 — an unknown address answers 404.
- **F8** `tests/run-e2e.sh` › healthcheck_command — the health check command of the image succeeds in the running container.
- **F10** `tests/e2e/test_lam.py` › test_set_variables_override_the_existing_configuration — on the volumes of an existing installation, the set `LDAP_SERVER`, `LAM_LANG` and `LAM_PASSWORD` replace the server, the language and both password hashes in the profile and the main configuration; the password is stored only as a hash.
- **F10** `tests/e2e/test_lam.py` › test_set_password_opens_the_main_configuration — the set `LAM_PASSWORD` opens the main configuration of the existing installation, its old password no longer does.
- **F10** `tests/e2e/test_lam.py` › test_set_ldap_server_is_used_for_the_login — the login works against the server of the set `LDAP_SERVER`, while the existing profile named an unreachable one.
- **F10** `tests/e2e/test_lam.py` › test_unset_variables_leave_the_existing_configuration_alone — the administrator, the account types, the login method, the suffixes, the tree view and the configuration storage of the existing installation stay as they were, with their variables unset.

## Image contract

- **F1** `tests/module-contract.sh` › modules_of_php-fpm, modules_of_php — php-fpm and the PHP CLI load every module of `tests/expected-modules.txt`, gettext among them.
- **F2** `tests/config-contract.sh` › preconfigure_prepended, preconfigure_syntax — php-fpm runs the preparation before every request, and it parses.
- **F3** `tests/config-contract.sh` › no_default_lam_password, no_default_lam_configuration_password — the image sets no password.
- **F4** `tests/config-contract.sh` › volume__etc_ldap-account-manager, volume__var_lib_ldap-account-manager — both volumes of the old image are declared.
- **F7** `tests/image-contract.sh` › no sh, no bash, no busybox, no perl — both images are headless.
- **F7** `tests/image-contract.sh` › not_root — both images run as an unprivileged user.
- **F8** `tests/config-contract.sh` › healthcheck_declared — the php-fpm image declares its health check.
- **F10** `tests/config-contract.sh` › no_default_lam_lang, no_default_ldap_server, no_default_ldap_domain, no_default_ldap_base_dn, no_default_ldap_users_dn, no_default_ldap_groups_dn, no_default_ldap_user, no_default_lam_configuration_database, no_default_lam_configuration_host, no_default_lam_configuration_port, no_default_lam_configuration_database_name, no_default_lam_configuration_user — the image presets none of the configuration variables, so only a value the operator sets is applied to an existing configuration.
- **F11** `tests/config-contract.sh` › session_upload_progress_off, session_upload_progress_locked, fatal_error_backtraces_locked — `php-fpm -i` reports `session.upload_progress.enabled` Off, and `php-fpm -tt` shows the pool locking it and `fatal_error_backtraces` off.

## Compose contract

- **F12** `tests/compose-contract.sh` › docker-compose_ports_bind_address, readme_example_ports_bind_address, selftest_fixed_address_detected, docker-compose_rendered_every_address, docker-compose_renders_without_warning, docker-compose_rendered_bind_address, latest_is_the_current_nginx_build — every port published in `docker-compose.yml` and in the YAML example of the README starts with `${BIND_ADDRESS:+${BIND_ADDRESS:-}:}`, and a bare entry or one with a fixed default address is detected; `docker compose config` renders without a warning, and it renders no host address while `BIND_ADDRESS` is unset or empty and `192.0.2.10` on every port when it is set; the compose file names `mwaeckerlin/lam` without a tag, which the shared workflow publishes as `latest`, built from the same `nginx` stage as `mwaeckerlin/lam:nginx` (F9).

## Workflow contract

- **F9** `tests/pipeline-contract.sh` › test_reads_built_image — no npm script named `test` or `test:*`, no pre or post script and no script they call with `npm run` builds an image, so the test step of the pipeline tests the image of its build step (regression: `npm run build` inside `test:image` built the image a second time and resolved its parent images again).
- **F9** `tests/workflow-contract.sh` of `mwaeckerlin/scratch` — the reusable workflow selects exactly the images a repository publishes; this repository calls it from `.github/workflows/docker.yml`.

## Runner contracts

These contracts check the test tools with synthetic Docker results; they do not replace the real image and E2E checks. Run them with `npm run test:ownership`.

- `tests/stack-ownership.sh` checks the actual runner and cleanup helpers with a fake Docker command. Failed container, volume or network listings, foreign owners, missing owner labels and mixed ownership leave the stack untouched. The volume/network cases include stacks with no containers and a successful cleanup control for owned resources. A held lock prevents a second invocation from changing the stack.
- `tests/stack-ownership.sh` checks that failed initial cleanup stops startup, successful cleanup preserves a successful result, failed final cleanup makes a successful run fail, and an existing failure keeps its exit status. Image lookup failure is distinct from a successful empty listing; cleanup removes only the test image tags it owns.
- `tests/images.sh` builds private test tags derived from the checkout path, passes those tags to image, PHP-module and configuration contracts, and removes them after success or failure. The ownership suite checks the exact image arguments, failed lookup/removal, contract exit status and the lock held through the operation.
- The ownership contract checks the final user of the Python client and LDAP fixture images, the user selected for both upgrade seeds and the test client, and the labels on the container used to read the image user. The seeds and client use the UID and GID read from the PHP image under test.
- **F7** `tests/stack-ownership.sh` exercises Docker statuses `127`, `126`, `125` and `0` through the interpreter probes of `tests/image-contract.sh`. Only `127` proves absence; a runnable program or a failed probe fails the headless check.

Run the full regression with `npm test`; individual groups have their own package.json scripts.
