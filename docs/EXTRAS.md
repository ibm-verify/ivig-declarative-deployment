# Extras not included in the original product

## Enhanced approach to securing sensitive data

Sensitive data such as passwords or encryption keys should not be hardcoded in source code or built into container images. While storing clear text sensitive data is strictly prohibited, it is even discouraged to store sensitive data in Git or other source control repositories in encrypted form. Further, passing sensitive data to containers via K8s configmaps is also deemed inappropriate.

### Proper separation of sensitive and non-sensitive data

Proper separation of sensitive and non-sensitive data is a security measure in itself and a prerequisite to enabling additional layers of data protection. All sensitive data is encapsulated in K8s Secrets.

### Dynamic credential injection

This enhancement moves the credential injection and data folder initialization logic into initcontainers of both the `isvgimconfig` pod and the main application `isvgim`.

Initcontainers run when the deployment/stateful set is started and terminate once the initialization task is accomplished. The initialized data folder (containing the preconfigured property files with sensitive data encrypted) is copied to an ephemeral (non-persistent) volume shared by the initcontainer and the main container. Once the initcontainer terminates, the main container is started, which takes configuration data from the shared ephemeral volume.

This encapsulation of the initialization logic serves two purposes: ease of maintenance and security hardening. Ease of maintenance is realized through simpler, leaner main containers with reduced amount of references to other K8s resources, and the fact that each container focuses on one particular task. Hardening happens by eliminating the need to expose sensitive data via environment variables within long running containers and thereby decreasing the attack surface (environment variables cannot be deleted within the lifecycle of a given container).

### Improved protection of data encryption keys

This enhancement implements a more secure but at the same time also more convenient approach to protecting sensitive data.

IVIG encrypts sensitive data in property files and also in LDAP via AES, the key used for data encryption is stored in a JCEKS keystore, which is password protected. (Technically, both the keystore and the key entry within it is protected with the same password.) After initial configuration, this password is stored in obfuscated form in the binary file `encryptionKey.properties`. Version 11 introduces another level of encryption - the data encryption key itself is randomly generated during initial configuration and before being stored to the keystore, another randomly generated AES key is used to encrypt the data encryption key. This key encrypting key (KEK) is stored in an obscurely named subdirectory in a file named `masterKey.key`.

The original starterkit requires all these files and directories to be stored under the `data` directory, which would be typically put under version control...

Key benefits of the alternative approach implemented here:
- eliminates the need to store `encryptionKey.properties` which contains the obfuscated keystore password
- does not require KEK (`kek*/masterKey.key`) to be put under version control at all
- does not even store the JCEKS keystore in git
- integrates well with an external vault for securely storing the actual data encryption key (DEK)
- uses a dynamically generated random keystore password (which changes on each restart of the container)
- encrypts DEK with a random KEK which also changes whenever the container is restarted
- securely injects the DEK dynamically into the keystore, in a well isolated manner before the main container starts
- ensures backward compatibility: if a keystore is supplied via a K8s secret, it is used in the traditional way along with the master key and `encryptionKey.properties` stored in the same K8s secret

### Interoperability with external secret management systems such as HashiCorp Vault

Interoperability with Vault or other secret management systems is achieved via the use of External Secrets. The External Secrets Operator interacts with [HashiCorp Vault](https://www.vaultproject.io/), [IBM Cloud Secrets Manager](https://www.ibm.com/cloud/secrets-manager) or external secret management systems like [AWS Secrets Manager](https://aws.amazon.com/secrets-manager/), [Google Secrets Manager](https://cloud.google.com/secret-manager), [Azure Key Vault](https://azure.microsoft.com/en-us/services/key-vault/), [CyberArk Conjur](https://www.conjur.org/).

The optional Vault integration can be configured via `general.install.externalSecret` selectively for various credentials, image pull secret and x509 keys and certificates, and is disabled by default.

The following secrets can be individually toggled via `general.install.externalSecret.*`:
- `mqcreds`, `oidccreds` and `extcreds`: MQ, OIDC and platform credentials, support external secrets since 2.1.2
- `regcred`: image pull secret, supports external secrets since 2.1.2, can be actively managed since 2.2.5
- `isvdcerts`: since 2.3.3, enables externalization of LDAP key and certificate along with trusted certificates
- `isvdcred`: stores LDAP admin credentials, can be configured as external secret since 2.3.3
- `isvdicerts`: as of version 2.3.3, enables externalization of ISVDI key and certificate along with trusted certificates
- `isvgimcerts`: includes all files under the cert directory, which can be sourced from vault since 2.3.3
- `mqcerts`: since 2.3.3, allows the use of external secrets for MQ key and certificate plus trusted CA certs
- `pgcerts`: allows the use of external secrets for Postgres key and certificate, available since 2.3.3
- `pgcreds`: enables externalization of DB and DB Admin credentials since 2.3.3
- `metricscreds`: enables liberty metrics credentials to be provided externally since 2.3.7

Note:
- configuring `isvdcerts` and `isvdcred` as external secrets only makes sense if `general.install.deployLdap` is enabled
- similarly, enabling an external secret for `isvdicerts` is only effective if ISVDI is deployed by the Helm chart (`general.install.deployIsvdi`)
- setting `pgcerts` and `pgcreds` to `true` will not have any effect unless `general.install.deployDb` is also enabled

## Enhancements for General Hardening

Various security measures can be enabled via custom flags not included in the original product. Flags can be activated by setting `server.flags.*` to `true` in `values-config.yaml`.

Specifying an unknown flag on a vanilla (non-enhanced) container will yield the error message `./work/parseYaml.sh: line 57: handle_*: command not found` but not cause further errors.

### Secure session cookies

A secure session cookie informs the browser to send the session cookie back only over an HTTPS connection. When this feature is enabled, session cookies over an HTTP connection no longer work. Further, session cookies should instruct the user agent to not expose cookie content to client-side scripts in order to mitigate cross-site scripting (XSS) attacks.

To activate the security measures above, set `server.flags.secureSessionCookies` to `true` in `values-config.yaml`.

When this flag is set, Liberty Application Server configuration is amended during initialization with the following `httpSession` properties:
- `cookieHttpOnly`: Specifies that session cookies include the HttpOnly field. Browsers that support the HttpOnly field do not enable cookies to be accessed by client-side scripts. Using the HttpOnly field will help prevent cross-site scripting attacks.
- `cookieSecure`: Specifies that the session cookies include the secure field.

Note that this flag is not available in the original product. *Patch accepted and included in 11.0.3.0*

### HTTP Strict Transport Security (HSTS)

HTTP Strict Transport Security (HSTS) is a security policy mechanism that forces web browsers to interact with websites exclusively through secure HTTPS connections. It prevents attackers from downgrading connections to insecure HTTP, protecting against man-in-the-middle attacks and cookie hijacking by ensuring all traffic is encrypted. The server sends a Strict-Transport-Security header to the browser, instructing it to only use HTTPS for a specified time (via max-age).

By default, HSTS header is set for any URL under `/itim`, but endpoints outside of this context (such as `openapi`, `enrole` or `metrics`) are not protected. To globally activate this security measure, set `server.flags.globalHSTS` to `true` in `values-config.yaml`.

When this flag is set, Liberty Application Server configuration is amended during initialization with `webContainer` property `addStrictTransportSecurityHeader` to globally enable the HTTP Strict Transport Security (HSTS) header for HTTPS responses and set value  `"max-age=31536000;includeSubDomains"` for that header.

Note that this flag is not available in the original product. *Patch accepted and included in 11.0.3.0*

### Hide server version

Server version disclosure enables the attacker to find vulnerabilities easier, potentially leading to targeted attacks with version specific exploits. Therefore, production systems should take measures to avoid sending detailed server version information.

To make the identification of the exact Application Server version harder, set `server.flags.hideServerVersion` to `true` in `values-config.yaml` which yields the following:
- disable Liberty welcome page: the welcome page is enabled by default, so accessing the root context displays the Open Liberty welcome page with version information
- remove server header: these headers are enabled by default, so server version/implementation information is returned to the caller in certain situations
- disable `X-Powered-By` header: in servlet-4.0 and earlier, the `X-Powered-By` header is set by default

Note that this flag is not available in the original product. *Patch accepted and included in 11.0.3.0*

## Further improvements

### Find and call adapter initialization scripts on startup

Verify Directory Integrator allows additional configuration scripts to be specified via yaml configuration, but the absence of such scripts causes a crash loop by default. For some adapters, including the ISVA adapter, to function properly, additional initialization logic is needed, which is typically implemented via scripts in the solution directory, stored on the PVC of ISVDI. The original initialization process consists of multiple steps:
1. Start ISVDI without config scripts required by the adapter
2. Use the bundled `adapterUtils` scripts to copy required files to PVC (which requires a running ISVDI container)
3. Amend yaml configuration to reference the custom init script on the PVC
4. Restart the container for the updated init logic to take effect

This creates a chicken and egg problem which does not play well with declarative deployment, as initialization requires a phased approach and deploying the final desired state right away would not yield a correctly functioning environment. This flaw is fixed in version 2.3.6 by adding logic that finds and calls adapter initialization scripts on startup and with that, avoids crash loops caused by missing scripts.

Specifically, at startup of the ISVDI pod, first the directory `/home/isvdi/init` (populated via configmap), then the directory `scripts` within the ISVDI solution directory (located on the PVC, it may or may not exist) are scanned for files matching the patterns `override-*.sh` and `init-*.sh`, which then are called in lexicographic order. It is advised to implement these scripts with the order of precedence in mind to avoid overwriting changes made by other init scripts already called.

ISVDI init script autodiscovery is intentionally run right after `initAdapterContainer.sh` so `setHostname.sh` would be executed after autodiscovered init scripts are run. This avoids a potential issue where changes made by `setHostname.sh` could be overwritten by autodiscovered scripts on some setups, specifically by an ISVA adapter init script which replaces the original `ibmdisrv` script with an adjusted version, where the original at that point would have already been modified by `setHostname.sh`.

A [script to override default RMI Dispatcher properties](examples/override-itim_listener.properties.sh) is provided as a reference in the [examples](examples) directory, it is intended to be adjusted and then placed under `config/adapters` so it will be included in the configmap and picked up by autodiscovery.

### Avoid deadlocks on restart

With the original starterkit, a `rollout restart` causes a deadlock for ISVDI and ISVART (when `storage.mode` is set to `ReadWriteOnce` or `ReadWriteOncePod`), and also MQ, LDAP and DB (always, with any value of `storage.mode` in `values.yaml`) when starting the new pod on a different node. A known workaround is to manually scale the deployments down to `0` replicas, wait for the old pods to die and release the volume, and then scale back up.

When running a `kubectl rollout restart deployment` on a K8s deployment that utilizes a ReadWriteOnce (RWO) PersistentVolumeClaim, the rolling update can become permanently deadlocked:
- access mode `ReadWriteOnce` specifies that a volume can only be mounted as read-write by a single worker node at a time
- access mode `ReadWriteOncePod` restricts the volume to be mounted as read-write by a single pod in the cluster at a time
- during a default `RollingUpdate`, K8s attempts to spin up a new pod before terminating the old one
- if the scheduler places the new pod on a **different node**, that node cannot attach the volume and hangs indefinitely in `ContainerCreating` state preventing the rollout from ever completing

This project eliminates the deadlocks of ISVDI, ISVART, MQ, LDAP and DB on restart via a cleaner approach without manual steps involved:
- When `ReadWriteMany` (RWX) access mode is configured via `storage.mode` in `values.yaml`, ISVDI and ISVART will use `RollingUpdate` deployment strategy with zero-downtime across multiple nodes. **Warning:** The configured storage class must support RWX access mode, otherwise PVC creation during initial deployment will remain in pending state and never complete. This might need infrastructure configuration changes.
- When `ReadWriteOnce` or `ReadWriteOncePod` access mode is configured via `storage.mode` in `values.yaml`, the Helm templates will automatically set the deployment strategy of ISVDI and ISVART to `Recreate`. This forces K8s to terminate all existing pods and release the volume lock before creating new pods during restart. A few seconds of downtime is introduced during updates of ISVDI and ISVART, but volume attach conflicts are completely eliminated allowing a clean `rollout update`. In practice, the downside is negligible, considering the case where RWX storage is not available or preferred.
- IBM MQ can use RWX storage exclusively for a specific deployment architecture called a Multi-Instance Queue Manager. Otherwise, if one attempts to run multiple active IBM MQ pods simultaneously against the same RWX storage path, data corruption will occur immediately. Therefore, the `mqshare` deployment will always use `ReadWriteOnce` storage (regardless of `storage.mode` configured in `values.yaml`), but apply a deployment strategy of `Recreate` and set the number of replicas explicitly to `1`. There will be at most 1 active pod at any point in time and a clean `rollout restart` is enabled with a few seconds downtime. *Patch accepted and included 11.0.3.0*
- Similar measures are taken for the optional internal LDAP (`isvd-replica-1`) and DB (`postgres`) deployments in order to ensure that the PVCs are not simultaneously accessed by multiple pods. PVCs of these components use `ReadWriteOnce` storage regardless of `storage.mode` configured in `values.yaml`, deployments use a deployment strategy of `Recreate` and set the number of replicas explicitly to `1` in order to avoid deadlocks on restart as well as data corruption resulting from multiple concurrent writers. *Included in 11.0.3.0*

## Bugfixes

Some bugs identified in the original product carry high impact and therefore are fixed locally in this project. Dynamically patched fixes are applied to bridge the gap until an official fix is delivered with a future version of the original product which might happen only up to a few months after discovery. Once a bugfix is delivered upstream, these local fixes are retired.

### Correctly import all certificates from PEM files

During container initialization, certificates are read from PEM files and added to truststores and keystores. Due to a bug in IVIG, only the first entry from a PEM file is processed, causing certificate validation errors when PEM files consisting of multiple entries are used. This project fixes the bug by overriding `parseYaml.sh` in the IVIG container with a tweaked version that properly imports all certificates from PEM files when building the truststores. *Patch accepted and included in 11.0.3.0*

### Correctly handle long passwords

A bug inherited from the original product is corrected. Platform credentials (specifically LDAP, DB, DBADMIN, APPSERVER, ISIMSYSTEM and MAIL) consisting of 48 or more characters would yield errors. This issue is addressed in this project and the fix is expected to be delivered with a future version of the original product as well. *Fixed in 11.0.2.0*

### Fix a handful of bugs caused by an erroneous repeating pattern in scripts

Multiple bugs were introduced in 11.0.2.0 with the common root cause of improper quoting preventing wildcard expansion in shell scripts and thereby breaking functionality that used to work in earlier versions.
- Custom java extensions such as workflow, script or REST, are not loaded *Patch accepted and included in 11.0.3.0*
- Broken keystore migration (superseded in this project, but fixing anyway) *Fixed in 11.0.3.0, but better fix available* *Patch accepted and included in 11.0.3.1*
- Broken certificate renewal (obsoleted by this project, but fixing anyway) *Patch accepted and included in 11.0.3.0*
