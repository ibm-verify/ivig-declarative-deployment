# Changelog

All notable changes to this project will be documented in this file.

## 2.5.5 (2026-12-24)

This version enables upgrade to IVIG 11.0.3.1 and eliminates a cosmetic error

The upgrade to 11.0.3.1 per se does not require changes to Helm templates. Container image tags are updated and dynamic patching is extended to cover the new IVIG version. A brief summary of changes is listed below.

Update image tags in `values.yaml` as follows:
- IVIG and AE to 11.0.3.1
- ISVD components to 11.0.2.0
- MQ to 10.0.0.6

Add tweaks patch for 11.0.3.1 with the following updates compared to tweaks patch for 11.0.3.0:
- remove 2 changes for `processOptions.sh` shipped with 11.0.3.1
- remove 1 change for `migrateKeystore.sh` shipped with 11.0.3.1
- add new patch for `processOptions.sh` to eliminate cosmetic error (see below)

Eliminate cosmetic decryption error during liberty metrics setup:

With 11.0.3.0, the upstream product changed the way how liberty password is configured. A password provided via `server.options.data` is now expected to be encrypted via `encryptionHelper.sh`, cleartext password will not work any more.

Unfortunately, this updated behavior still requires one to store the encrypted password in Git. The design principles of the declarative deployment method are in confict with requiring the end user to store password even in encrypted form in Git, therefore, dynamic injection of the liberty password from an external source (such as Vault) via External Secrets is still the recommended approach.

While dynamic injection continued to work on 11.0.3.0 (after hotpatching), a cosmetic issue was observed: error CTGIMO047E printed to standard output and a log entry capturing a stack trace of `IllegalBlockSizeException` during startup of the main container (during `processOptions.sh` execution). This harmless but misleading output is eliminated by a new hotpatch against `processOptions.sh` which simply skips a decryption attempt if no password was provided via config in `server.options.data` (set to `null` which is strongly recommended with declarative deployment since version 2.3.7).

With the new hotpatch, an externally injected liberty metrics password takes precendence over one set in config via `server.options.data`.

## 2.5.4 (2026-12-10)

This version enables the deployment of all 3 editions and hardens certificates

In addition to IVIG Lifecycle edition, Enterprise and Compliance editions can also be deployed. While the Analytics Module is not supported (documented as out of scope), some features of IVIG Enterprise and Compliance, such as Access Risk Control, become available if an appropriate license key is provided via `general.license.riskKey`.

Pod annotations for product ID and name will be set dynamically based on the type of the risk key. In this step, validity of the license key is not checked, the decision is based merely on the type of the key.

On each start of IVIG, the first pod (the replica with ordinal index 0 of the StatefulSet `isvgim`) will process the risk key as follows:
- key is extracted from `general.license.riskKey`
- valid keys are used to update global settings in the database
- any previously configured key is replaced by the currently provided valid key
- any invalid key is silently skipped
- if the DB cannot be reached, the pod still starts with any key already stored
- for practical reasons, this logic is carried out with a timeout of 7 seconds
- when done or timed out, the default startup sequence of the pod is executed

Once the application is up and running, the product edition activated can be confirmed on the Admin UI (under About/Edition).

Another enhancement is to use secp384r1 elliptic curve to generate certificates.

Elliptic curve prime256v1 (also known as NIST P-256) is no longer recommended for new deployments and is being phased out for existing ones.

New certificate signing requests will automatically be generated with secp384r1 (NIST P-384) private keys, and any new internal CA will use such private key as well.

To switch to secp384r1 keys, remove `*.csr` and `isvgimRootCA.*` and run `cert-setup.sh` (without arguments) or for finer-grained control `cert-util.sh --create` with additional options as required. (One may manage certificates via alternative means, e.g. to enable custom PKI integrtion.) Once done, make sure to update secrets in Vault or other external secret provider if external secrets are used. Changes will take effect once pods are restarted.

This update is made due to recent discoveries in cryptanalytics also echoed by government security advisories and CA distrust deadlines of all major web browsers. The measure provides a transition until publicly trusted post-quantum TLS certificates are supported in browsers and all components support Merkle Tree Certificates or Composite ML-DSA.

## 2.5.3 (2026-11-19)

This version optimizes health check probes and extends deadlock elimination

Optimized health check probes enable faster application start by reducing delays while they still gracefully handle situations where startup takes longer, e.g. during LDAP upgrade. Health check probes are tuned for isvgim, isvd, mqlocal and mqshare as follows:
- startup probes are triggered after a shorter initial delay
- higher failure threshold specifically for startup probes by default
  - isvd and isvgim startup probes are allowed to fail 30 times
  - mqlocal and mqshare startup probes are allowed to fail 10 times
- initial delay of readiness and liveness probes is set to 0 (these are
  triggered immediately after startup probe successfully completes)
- failure threshold for readiness and liveness probes remains 3 by default

This release also enhances deadlock elimination to cover `RWOP` access mode as well. Access mode `ReadWriteOncePod` limits access to only one pod across the entire cluster. It helps prevent write conflicts, race conditions and data corruption in stateful workloads that require strict single-pod access. This access mode graduated to GA with K8s v1.29. The deadlock elimination logic introduced in 2.4.7 is extended to also cover `storage.mode` set to `ReadWriteOncePod` in `values.yaml`.

Documentation updates:
- add examples directory under docs
  - move `argo-app-manifest.yaml` to examples
  - add `override-itim_listener.properties.sh` to examples
- EXTRA: mention example script `override-itim_listener.properties.sh`
- PURE-HELM: amend pod and service list in metadata injection section
- `values-config.yaml`: add comments for all extra keys for reference

## 2.5.2 (2026-11-05)

This version includes improvements for ISVDI, an IVIG image update and docs

Implement simpler and more flexible volume mounting in ISVDI. Rather than hardcoding individual script files to be mounted under `/home/isvdi`, all files from the ConfigMap `isvgimsdi` are mounted to `/home/isvdi/init`. The directory `/tmp/isvgimsdi` is populated via K8s secret `isvdicerts` only, and `YAML_CONFIG_FILE` is loaded from `/home/isvdi/init/isvdi_config.yaml`. This results in a simpler, flexibly extensible configuration, eliminates projected volumes and redundant mounting of the same files to multiple paths. It allows including new scripts in a declarative manner, without having to modify the Helm templates, and without having to pre-populate the PVC with scripts which would inherently imply a phased approach.

Enhance ISVDI init script autodiscovery introduced in 2.3.6 to first scan directory `/home/isvdi/init` (populated via ConfigMap), then the directory `scripts` within the ISVDI solution directory (located on the PVC, it may or may not exist).

Further improvements:
- disable `general.json-logging` in `isvdi_config.yaml` by default (it fails)
- use `identity-manager:11.0.3_FP0000_HF01`: hotfix + base OS security update

Documentation updates:
- add comment in `values.yaml` to clarify where `storage.mode` is used
- add troubleshooting for 256KB vs 1MB ConfigMap limit with client-side apply
- add troubleshooting for OutOfSync Argo CD with server-side apply enabled

## 2.5.1 (2026-10-29)

This version enables declarative setup of external user registry

The release introduces a Helm template to define EUR configuration in a declarative manner. Structure and format of the configuration fields are identical to those of starterkit, with the exception of how sensitive data is handled. While starterkit requires the `bindPassword` and `isimsystemPassword` to be included in `config.yaml` during installation, this project does not read those passwords from a configuration file but applies the already established more secure approach (including the option for Vault integration) to these credentials as well. 

External registry configuration is activated if the following conditions are met:
- the field `general.install.useExternalRegistry` is `true` (`false` by default)
- the section `externalRegistry` is not empty (stubs provided by default)

An old `values-config.yaml` file lacking these fields is gracefully handled, keeping external registry inactive unless explicitly activated.

With external registry inactive, `enRoleAuthentication.properties` is generated to match the product defaults: the default identity mapper is configured, `enrole.authentication.registry.external` is set to `false` and other `enrole.authentication.registry.*` properties are emtpy.

Changes associated with external user registry support:
- `enRoleAuthentication.properties`: new Helm template
- `enRole.properties`: template expression for `enrole.appServer.realm`
- `values-config.yaml`: enhance with new configuration keys
- `secrets-setup.sh`: generate strong random password for the EUR bind user
- `secrets.yaml.envsubst`: add reference
- `pre-init.sh`: add dynamic credential injection for EUR bind password
- K8s Secret `extcreds`: add `EXT_EURBIND_PASSWORD` if external secret disabled
- VAULT documentation: update secret structure in code listing

Further, this version adds a minor improvement to ensure idempotent behavior of the init container: Address edge case where an `emtpyDir` (tmpfs) volume is not wiped between successful init container runs. This may happen when the Pod sandbox recycles and the init container is rerun but the Pod remains active.

## 2.5.0 (2026-10-22)

This version enables an upgrade to IVIG 11.0.3.0 and delivers improvements.

A couple of major enhancements shipped with 11.0.3.0 such as FIPS related improvements, ISVART as well as several bugfixes have already been included in 2.4.1, 2.4.7, 2.4.8, 2.4.10 and 2.4.11 (see details in the changelog sections of these versions). This changelog section only lists updates since the last release of this project.

Changes related to the update from 11.0.2.0 to 11.0.3.0:
- keystore: transition from IBM JRE to OpenJDK in a backward compatible way
- add `scim.websocket.response.timeout` to `enRole.properties` (for ISVART)
- include upstream analytics changes (although analytics module is out of scope)
- deliver tweaks for 11.0.3.0 via dynamic patching (see details below)
- update README and explicitly note in EXTRAS what is fixed/included in 11.0.3.0

New hotpatch for IVIG 11.0.3.0 and updates to ISVDI 11.0.0.1 hotpatch:
- remove dynamically patched chnages accepted and included in 11.0.3.0
- patch wrong quotation around `$JWT` in `processOptions.sh`
- re-add ability to dynamically inject liberty metrics password (e.g. via vault)
- keep our patch to `migrateKeystore.sh`, see EXTRAS
- keep our customizable java heap size tuning for `DBPurge` and WLP
- convert patching logic for ISVDI `java.security` for FIPS to use `sed`
- adjust ISVDI patch with up-to-date FIPS140-3 provider data (original expired)

Further changes:
- cosmetic (comment-only and whitespace) changes in `values.yaml` and analytics
- update to roadmap

Technical details on the ISVDI patch update:

The patching logic for ISVDI `java.security` is rewritten to use GNU `sed` instead of `patch`. The `patch` command available in the container is a stripped-down, feature-limited implementation delivered via BusyBox 1.35. Similary, `ed` and `vi` are also provided by BusyBox and feature-reduced to the point that makes them unsuitable for dynamic patching.
    
The content of the patch is adjusted to add up-to-date FIPS140-3 provider data, the one originally bundled expired on 2026-09-21 and did not reference a valid FIPS140-3 certificate.

## 2.4.12 (2026-10-15)

New dynamic patching mechanism without `ex` dependency, other minor improvements

This version delivers a complete rewrite of the dynamic patching mechanism introduced in 2.4.1 (see changelog entry of 2.4.1 for details). Recent base image RHEL 9.8 ubi9-minimal does not include `ex` any more, it is drastically trimmed down to reduce both image footprint and post-attack surface. The patching mechanism is therefore reimplemented to only depend on `sed` and `sha1sum` as a preparation step for the upcoming switch to this new base image. The net effect of the patch for 11.0.2.0 remains the same.

Further, this version fixes an issue around `DBPurge` caused by a typo in the DB2 JDBC Driver FQCD.

A handful of small improvements to comments and markdown docs are also included:
- correct spelling and capitalization in markdown files
- fix typos and capitalization in source code comments
- adjust phrasing: comment-only changes in `values.yaml`

## 2.4.11 (2026-10-08)

This version enables optional deployment of `isvart`.

IBM Verify Identity Governance Unified Adapter Runtime (referred to as `isvart`) is a Node.js based adapter framework available as a separately licensed optional component for both IVIG and IBM Verify SaaS. Configuration keys in `values-config.yaml` and certificate management logic for this component are available since 2.4.0, this version ships a modularized set of Helm templates and updated `values.yaml` to enable optional deployment of `isvart`.

The enhancement of this project to enable declarative deployment of `isvart` is delivered based on inspecting, analysing and testing the publicly available container image recently published. Official documentation and classic install scripts (starterkit) covering `isvart` are expected to arrive when version 11.0.3.0 of IVIG is released.

Objectives:
- work with `adapter-runtime:11.0.3.0 (ART_VERSION=1.0.1, BUILD_TAG=Dev_68785)`
- conditionally render Helm templates under `smarterkit/templates/isvart`
- eliminate issue: container by default uses plaintext password in config file
- store no password in `values.yaml` or other files in Git (not even encrypted)
- avoid deadlocks by adjusting deployment strategy based on storage access mode
- allow to configure number of replicas the deployment will be scaled up to

## 2.4.10 (2026-10-01)

This version delivers multiple improvements around FIPS compliance normalizing redundant configuration and enabling stricter security settings. Changes are grouped along the components they affect: global, Liberty, MQ and ISVDI.

1. Normalize redundant FIPS and auditLog flags, add warnings to config file
   - Resolve redundant FIPS flags, use `values.yaml` as the single source. Dynamically initialize `server.flags.enableFIPS`  based on key `fips` defined in `smarterkit/values.yaml`, and clearly document that setting `server.flags.enableFIPS` in `values-config.yaml` has no effect.
   - Additionally, clarify that `general.install.enableAuditLog` is not read from `values-config.yaml`, and `services.isvd.auditlog` defined in `smarterkit/values.yaml` is used as the single source. This was already documented implicitly, but mention it explicitly to help user new to the project.
   - Add comments in `values-config.yaml` to warn users transitioning from starterkit to not include sensitive data in this file.

2. Fix liberty metrics password encryption when FIPS is already enabled
   - The out-of-the-box `processOptions.sh` script fails to correctly setup liberty metrics when FIPS has already been enabled. The root cause is that with FIPS already enabled, an IBMJCEPlusFIPS 140-2 deprecation warning message is prepended to the AES-encrypted password. This value is then used instead of just the encrypted password when generating the liberty metrics configuration file, yielding unusable liberty metrics user definition.
   - Although the default initialization logic invokes `processOptions.sh` before calling `enableFIPS.sh`, the liberty metrics configuration logic is patched to correctly function with and without FIPS already enabled.

3. Adjust MQ for FIPS and TLS 1.3
   - Set `SSLFIPS` to YES/NO via Helm template based on FIPS setting defined in `values.yaml`. This additional step ensures that FIPS activated on container startup via the `MQ_ENABLE_FIPS` environment variable is not overridden via a subsequent `ALTER QMGR SSLFIPS(NO)` command in the bundled MQSC scripts.
   - Additionally, enable TLS 1.3 (1.2 and higher) for MQ.

4. Fix Directory Integrator JVM security for FIPS
   - If FIPS is enabled via `values.yaml`, dynamically patch `java.security` file of Directory Integrator to configure FIPS compliant security provider, secure random number generator and disable non-compliant TLS ciphers.
   - On ISVDI container startup `patch-java.security-for-fips_${VERSION}.sh` is called via `aux-config-programs` in `isvdi_config.yaml` if and only if FIPS is enabled. The version in the script name is dynamically substituted based on the ISVD version (read from `images.isvdi`) and a patch is provided for ISVDI version 11.0.0.1. **Warning:** If another version is deployed, the user MUST ensure a patching script following the naming convention above is available for the specific ISVDI version. An empty file will allow the container to start but not change the `java.security` file. A missing file will cause a crash loop.

Further, improvements are included to avoid deadlocks on restart of internal data tier deployments. Version 2.4.7 delivered changes to avoid deadlocks of ISVDI and MQ on restart. Deadlock elimination is extended to the optional internal data tier components, in particular the LDAP (`isvd-replica-1`) and DB (`postgres`) deployments in the same way already implemented for MQ.

**Warning:** The version of Directory Server components is set to 11.0.0.1. Although there are known issues when upgrading from older versions to this version, currently available 11.0.1.* versions where the upgrade issue is resolved introduce compatibility issues with IVIG. Therefore it is currently not feasible to move to 11.0.1.* without breaking product functionality.

In terms of documentation, new content is available on the following topics:
- PURE-HELM: document how to troubleshoot a restart loop of the isvgim StatefulSet
- EXTRAS: autodiscovery of adapter init scripts
- README: how to request support
- SECURITY: disclosure timeline of vulnerabilities reported

General documentation cleanup:
- Across all documentation, consistently capitalize the terms Kubernetes and K8s, Fixpack, Interim Fix and starterkit. References to directory names or commands are not affected. Code listings, verbatim output and source code in general is also left intact.
- Correct typos.

Additionally, this version introduces new Git dotfiles:
- `.gitattributes` to control line endings and hint on Helm templates
- `.gitignore` to help prevent unintended leak of sensitive data to Git
- document how certificate directory can be stored to Git if required

## 2.4.9 (2026-09-17)

Updates to repo forking and storage of license data, new meta/supporting files.

More detailed documentation is provided on advanced repository setup, specifically forking to destinations outside of the GitHub ecosystem (e.g. self-hosted GitLab or bare Git repo) which is a common case for real-life projects.

It is described how leaking license keys can be avoided by not storing such information under version control when using public Git repositories. Public Git repositories and private or corporate Git repos with restricted read access call for different approaches for storing such data. A requirement for public Git repos to move license data to a separate file not stored in Git is explicitly documented and the steps involved are described in detail. Code snippets in the TL;DR sections are updated accordingly to make it less likely that passive readers who skim and skip details accidentally miss these steps.

A general cleanup of code comments and documentation corrects typos, capitalization and trailing blanks.

Further, this release introduces new supporting files:
- `.secrets.baseline` to be used by `detect-secrets` to prevent secrets from entering the codebase
- security scanning pipeline and whitesource configuration
- `CODEOWNERS`, `SECURITY.md` and `CODE_OF_CONDUCT.md`

## 2.4.8 (2026-09-10)

This version includes updated base images, default settings and documentation.

There are multiple updates to base images referenced from within `values.yaml`:
- ISVDI to 11.0.0.1
- ISVD components to 11.0.1.0
- MQ to 10.0.0.0
- postgres to 15.18-bookworm
- kube-rbac-proxy from icr.io (instead of gcr.io)

Prior to this version, the namespace in `values.yaml` was set to `isvgim` on the master branch to maintain parity with the official installer, but set to `ivig-argo` on the demo branch to avoid conflicts when deploying to a cluster where a classic deployment already existed. While Argo CD and pure Helm related samples and listings used `ivig-argo`, the Vault integration guide included references to namespace `isvgim`, which carried the potential of confusing the users.

The following changes to defaults are effective for consistency and ease of use:
- change default namespace consistently to ivig-idm (code and all docs/samples)
- change default storage class to a more reasonable value (local-path)

Further, improvements to documentation are delivered:
- README: correct data tier init command in high level overview
- README: update future plans, further documentation and contacts sections
- VAULT: warning about developer mode (data loss) and clarification on CLI login
- ARGO-CD: explicitly remind the user not to forget data tier initialization
- PURE-HELM: extend, improve and restructure the troubleshooting section
- misc typos and rephrasing for clarity

## 2.4.7 (2026-08-13)

This version eliminates deadlocks of ISVDI and MQ on restarts.

With the original starterkit, a `rollout restart` causes a deadlock for ISVDI (when `storage.mode` is set to `ReadWriteOnce`) and MQ (always, with any value of `storage.mode` in `values.yaml`) when starting the new pod on a different node.

This version eliminates these deadlocks via a clean approach, without workarounds or manual steps involved:
- When `ReadWriteMany` (RWX) access mode is configured via `storage.mode` in `values.yaml`, ISVDI will use `RollingUpdate` deployment strategy with zero-downtime across multiple nodes. **Warning:** The configured storage class must support RWX access mode, otherwise PVC creation during initial deployment will remain in pending state and never complete. This might need infrastructure configuration changes.
- When `ReadWriteOnce` access mode is configured via `storage.mode` in `values.yaml`, the Helm template will automatically set the deployment strategy of ISVDI to `Recreate`. This forces K8s to terminate all existing pods and release the volume lock before creating new pods during restart. A few seconds of downtime is introduced during updates of ISVDI, but volume attach conflicts are completely eliminated allowing a clean `rollout update`. In practice, the downside is negligible, considering the case where RWX storage is not available or preferred.
- IBM MQ can use RWX storage exclusively for a specific deployment architecture called a Multi-Instance Queue Manager. Otherwise, if one attempts to run multiple active IBM MQ pods simultaneously against the same RWX storage path, data corruption will occur immediately. Therefore, the `mqshare` deployment will always use `ReadWriteOnce` storage (regardless of `storage.mode` configured in `values.yaml`), but apply a deployment strategy of `Recreate` and set the number of replicas explicitly to `1`. There will be at most 1 active pod at any point in time and a clean `rollout restart` is enabled with a few seconds downtime.

Further, a handful of updates to documentation are delivered:
- VAULT: troubleshooting and early verification/debug
- VAULT: a handful of clarifications for users not familiar with Vault
- PURE-HELM: advanced JDBC configuration
- code style

## 2.4.6 (2026-07-30)

This version ships restructured documentation and minor updates

Documentation changes:
- ARGO-CD: `general.install.license` corrected to `general.license` in doc
- ARGO-CD: tell to include regcred on dev setup, point to Vault integration doc
- VAULT: add notes and clarification, restructure
- PURE-HELM: split pure Helm standalone setup to separate file, tune README

Minor updates:
- change `general.license.accepted` to `false` by default
- change misleading comment in `data-tpl/enRoleMail.properties`
- add comment on non-default project & access control in app manifest
- explicitly mention regcred in sample app manifest
- tidy up Helm templates

## 2.4.5 (2026-07-23)

This version adds the ability to dynamically add metadata to pods and services

The ability to dynamically inject metadata into Helm templates allows turning static templates into highly adaptable infrastructure. Label and annotation injection centralizes metadata management, ensuring environment consistency and driving cross-system automation without hardcoding project specific metadata in Helm templates. Dynamically injecting these key-value pairs enables third-party tools to auto-discover resources, seamlessly route traffic via Ingress, or acts as the foundation for centralized log management by tagging log sources with environments, teams, or application names.

Further, this version includes the following documentation improvements:
- clarification on and code sample for retrieving the login URL after deployment
- detailed description on enabling inbound traffic via both NodePort and Ingress
- warnings/reminders for passive readers who skim and skip details
- clarification around prerequisite steps for external secrets
- minor doc updates in VAULT

## 2.4.4 (2026-07-16)

This version moves to a more recent External Secrets API version

Templates transition to non-beta External Secrets API, and with this change, all versions from 0.16.2 to 2.7.0 (current) of the External Secrets Operator version are supported when using the optional External Secrets integration.

Further changes:
- updates in README for clarity
- change default configuration in `values-config.yaml` to deploy internal data tier
- add SPDX tags to dynamically generated `*.properties` files

## 2.4.3 (2026-07-09)

This version enhances Vault integration and restructures the repo for packaging.

With this version, the repository structure is updated. The declarative deployment Helm chart is moved to its own top level directory `smarterkit` and the few remaining symlinks pointing outside of that folder are dereferenced. This change is carried out to facilitate packaging and distributing declarative deployment as a first-class deployment method for IVIG.

Further improvements:
- gracefully skip patching if no patch exists for given app version
- complete rewrite of Vault helper scripts to minimize dependencies to bash 3.2 and jq 1.5
- documentation updates for Vault integration and in general around secret management

## 2.4.2 (2026-07-02)

This version enables integration with secret management systems such as Vault.

Improved integration is geared towards any secret management platform supported by the External Secrets Operator in general, and covers HashiCorp Vault specifically in depth.

The integration deploys External Secrets for any secret marked as externally managed by setting `general.install.externalSecret.*` to `true`, and is available in two variants:
- Vendor agnostic way, where the ClusterSecretStore is expected to already exist and be configured against one of the secret management platforms supported by the External Secrets Operator
- Vault-based approach where the ClusterSecretStore and service account is automatically deployed

Detailed step-by-step guidance is provided for both variants.

## 2.4.1 (2026-06-18)

This version delivers a patching mechanism and uses it to alter files on startup rather than storing complete files to replace the original counterparts with. The patching mechanism features integrity checking and makes changes only if all files match, no fuzz factor and no heuristics are applied which is a conscious design decision when operating in a containerized environment. Patches are compact and efficiently deal with small changes in many large text files. A patch is specifically built for a certain image version and provides:
- new features/enhancements that extend the capabilities of the original product
- fixes to upstream bugs before product fix is publishes (could take months)
- field customizable, project specific tuning such as JVM heap size adjustment

The bundled `11.0.2.0-tweaks.patch` includes changes from all of these 3 categories.

Further, minor improvements in this version:
- propagate license acceptance from `values-config.yaml` to `isvgimconfig/config.yaml` same way it is already done for isvd and isvdi
- change `logs-im` and `logs-liberty` image from busybox to isvgim
- allow specifying the number of replicas for isvdi/dispatcher
- fix several typos in documentation
- document recommendations and guidance for multi-stage setup with Argo CD
- use a new MQ image (security update)
- rename `vault-setup.sh` to `secrets-setup.sh` to avoid confusion with HC Vault

Fixes to new upstream bugs:
- Custom java extensions such as workflow, script or REST, are not loaded
- Broken keystore migration (superseded in this project, but fixing anyway)
- Broken certificate renewal (obsoleted by this project, but fixing anyway)

## 2.4.0 (2026-05-21)

This version bases on upstream version 11.0.2.0 and delivers extra flexibility.

The upstream version adds support for Oracle DB 19c. Declarative deployment increases flexibility and robustness of JDBC configuration beyond what the original product supports. It reads and writes the JDBC URL formats the core product supports with a compatible logic, and additionally offers a new configuration parameter `db.forcedJdbcUrl` in `values-config.yaml` to explicitly set a JDBC connection string rather than providing hostname, port and database name. This allows automated deployment with advanced database configuration (such as load balancing and failover) from scratch, which is not offered by the original product.

New JDBC options one might use with this release:
- Oracle Thin Driver (basic SID style)
- Oracle Thin-Style Service Name (preferred modern syntax)
- Oracle Net Connection Descriptor - Full explicit descriptor
  - with SID or Service Name
  - explicit SSL configuration
  - multiple addresses, RAC, load balancing and failover
  - timeouts and other advances parameters
- DB2 Type4 Driver extra parameters
  - TLS version and cipher suite selection
  - high availability (HADR), failover and client reroute (ACR)
  - performance optimisation
  - many more advanced parameters
- Postgres Driver extra parameters
  - multiple hosts, failover and load balancing, read scaling
  - many more advanced parameters

This version proactively supports configuration properties and certificate generation for `isvart`, the Node-based adapter component. The original starterkit currently does not.

Further, minor improvements to the original K8s templates and scripts are cascaded to the enhanced counterparts in this project as well.

With this version, the repository structure is also updated. The `config` and `data` directories are no longer shared between starterkit and declarative deployment. The `config` folder under starterkit, hosts the original content and is not a symlink to `config` under `argo` any longer. Similarly, the `data` symlink is also deleted.

WARNING! Known issues of the original product during upgrade to 11.0.2.0:
1. The LDAP version deployed by the original product was changed and the current upgrade process may result in data loss. Therefore, this project sticks to the previous LDAP version by default to shield the common upgrade scenario from potential data loss. It is advised to manually upgrade the LDAP instance and change LDAP server image versions in `values.yaml` once data has been prepared.
2. `dbUpgrade.sh` is known to abort due to NPE in the ARCUpgrade module and leave the database in an inconsistent state. This potential defect is under investigation by the vendor. It does not impact new deployments but may occur when upgrading from a previous version. Taking a database backup is strongly recommended.

## 2.3.8 (2026-04-30)

This version delivers 3 hardening measures which can be selectively applied.

These measures can be enabled via custom flags not included in the original product. Flags can be activated by setting `server.flags.*` to `true` in `values-config.yaml`. Specifying an unknown flag on a vanilla (non-enhanced) container will yield the error message `./work/parseYaml.sh: line 57: handle_*: command not found` but not cause further errors.

A secure session cookie informs the browser to send the session cookie back only over an HTTPS connection. When this feature is enabled, session cookies over an HTTP connection no longer work. Further, session cookies should instruct the user agent to not expose cookie content to client-side scripts in order to mitigate cross-site scripting (XSS) attacks.

To activate the security measures above, set `server.flags.secureSessionCookies` to `true` in `values-config.yaml`.

HTTP Strict Transport Security (HSTS) is a security policy mechanism that forces web browsers to interact with websites exclusively through secure HTTPS connections. It prevents attackers from downgrading connections to insecure HTTP, protecting against man-in-the-middle attacks and cookie hijacking by ensuring all traffic is encrypted. The server sends a Strict-Transport-Security header to the browser, instructing it to only use HTTPS for a specified time (via max-age).

By default, HSTS header is set for any URL under `/itim`, but endpoints outside of this context (such as `openapi`, `enrole` or `metrics`) are not protected. To globally activate this security measure, set `server.flags.globalHSTS` to `true` in `values-config.yaml`.

Server version disclosure enables the attacker to find vulnerabilities easier, potentially leading to targeted attacks with version specific exploits. Therefore, production systems should take measures to avoid sending detailed server version information.

To make the identification of the exact Application Server version harder, set `server.flags.hideServerVersion` to `true` in `values-config.yaml` which yields the following:
- disable Liberty welcome page: the welcome page is enabled by default, so accessing the root context displays the Open Liberty welcome page with version information
- remove server header: these headers are enabled by default, so server version/implementation information is returned to the caller in certain situations
- disable `X-Powered-By` header: in servlet-4.0 and earlier, the `X-Powered-By` header is set by default

## 2.3.7 (2026-04-02)

This version improves ISVDI autodiscovery and liberty metrics configuration.

ISVDI init script autodiscovery is run right after `initAdapterContainer.sh` so `setHostname.sh` would be executed after autodiscovered init scripts are run. This improvement avoids a potential issue where changes made by `setHostname.sh` could be overwritten by autodiscovered scripts on some setups, specifically by an ISVA adapter init script which replaces the original `ibmdisrv` script with an adjusted version, where the original at that point would have already been modified by `setHostname.sh`.

A more secure way is implemented for handing over liberty metrics credentials, which does not require storing sensitive data in Git (not even in encrypted form). Both username and password can be left blank (empty or null) in `values-config.yaml` in which case missing data will be read from a K8s secret. This secret by default will be populated based on username in `values-config.yaml` and password specified in `secrets.yaml`, however, the secret can be marked as externally managed in which case it will be assumed to pre-exist (e.g. created and updated by Vault, see feature added in 2.1.2).

## 2.3.6 (2026-03-26)

This version delivers improved truststore creation for IVIG and additional flexibility for ISVDI.

During container initialization, certificates are read from PEM files and added to truststores and keystores. Due to a bug in IVIG, only the first entry from a PEM file is processed, causing certificate validation errors when PEM files consisting of multiple entries are used. This version fixes this bug by overriding `parseYaml.sh` in the IVIG container with a tweaked version that properly imports all certificates from PEM files when building the truststores.

ISVDI allows additional configuration scripts to be specified via yaml configuration, but the absence of such scripts causes a crash loop. For the ISVA adapter to function properly, additional initialization logic is needed, which is typically implemented via scripts in the solution directory, on a PVC. The original initialization consists of multiple steps:
1. Start ISVDI without config scripts required by the adapter
2. Use the bundled `adapterUtils` scripts to copy required files to PVC (which requires a running ISVDI container)
3. Amend yaml configuration to reference the custom init script on the PVC
4. Restart the container for the updated init logic to take effect

This creates a chicken and egg problem which does not play well with declarative deployment, as initialization requires a phased approach and deploying the final desired state right away would not yield a correctly functioning environment. This flaw is fixed by adding logic that finds and calls adapter initialization scripts on startup and avoids crash loops caused by missing scripts.

Additionally, a reasonable default value is used for nonexistent or empty `encryptionKey.properties` with the intention to avoid false positives during comparison of the desired state with the actual state (cosmetic improvement for Argo CD diff).

## 2.3.5 (2026-03-19)

This version improves flexibility of certificate creation and introduces minor improvements

The script `cert-util.sh` is enhanced to allow subjectAltName override for all auto-deployed components:
- IVIG itself via `ISVGIM_ALTNAME`
- MQ via `MQ_ALTNAME`
- Directory Server via `ISVD_ALTNAME`
- Directory Integrator via `ISVDI_ALTNAME`
- Postgres DB via `PGSQL_ALTNAME`

Note: Before this version, specifying subjectAltNames via environment variables was available for any additional component, but not for auto-deployed core components.

Further, a more compact, optimized mechanism is used to include certificates in ConfigMaps or Secrets, this change yields more intuitive, easier to read templates.

Cosmetic changes:
- trailing whitespace removal on the few files taken over from the original starterkit
- clearly indicate that the chart is not limited to deployments with external data tier

## 2.3.4 (2026-03-12)

This version delivers compatibility improvements of non-essential convenience scripts which can be run locally to quickly bootstrap an environment. Although GNU/Linux is the primary target platform, macOS support has been requested. The current version of macOS still ships with an extremely outdated bash version (3.2.57 from 2007) due to GPLv3 licensing issues. Convenience scripts are compatible with this old bash version as well as BSD sed and grep.
- make `cert-util.sh` work with bash-3.2
- make `cert-setup.sh` work with BSD sed
- update documentation of dependencies and compatibility

Further, a bug inherited from the original starterkit is corrected. Platform credentials (specifically LDAP, DB, DBADMIN, APPSERVER, ISIMSYSTEM and MAIL) consisting of 48 or more characters would yield errors. This issue is addressed in this project.

Minor documentation updates are also included, along with a section documenting advanced use of `cert-util.sh`.

## 2.3.3 (2026-03-05)

This version changes the approach how x509 certificates are passed to containers.

Cryptographic keys clearly qualify as sensitive data. Certificates, Certificate Signing Requests and similar files are inherently environment specific, while application configuration is predominantly stage agnostic within the same project. Although certificates (public keys) could be stored within Git without a security concern, it may be more manageable to handle private keys and certificates together, via Vault or a similar secret store. The same vehicle that can store private keys outside of Git and inject these at runtime can also be used to store and inject certificates.

The following concept is implemented for all files related to x509 certificates:
- remove all certificates, key, CSRs etc. from configmaps
- store certificates and related files to dedicated K8s secrets (opaque cert-secrets)
- define projected volumes to merge the contents of cert-secrets and configmaps
- mount projected volumes to existing directories to maintain compatibility
- apply conditional template rendering to selectively enable external secrets for such cert-secrets

This clean separation enables Vault integration for the following secrets which can be individually toggled via `general.install.externalSecret.*`:
- `mqcreds`, `oidccreds` and `extcreds`: MQ, OIDC and platform credentials, support external secrets since 2.1.2
- `regcred`: image pull secret, supports external secrets since 2.1.2, can be actively managed since 2.2.5
- `isvdcerts`: new, enables externalization of LDAP key and certificate along with trusted certificates
- `isvdcred`: stores LDAP admin credentials, can now be configured as external secret
- `isvdicerts`: new, enables externalization of ISVDI key and certificate along with trusted certificates
- `isvgimcerts`: new, includes all files under the cert directory, which can now be sourced from Vault
- `mqcerts`: new, allows the use of external secrets for MQ key and certificate plus trusted CA certs
- `pgcerts`: new, allows the use of external secrets for Postgres key and certificate
- `pgcreds`: new, enables externalisation of DB and DB Admin credentials

Note:
- configuring `isvdcerts` and `isvdcred` as external secrets only makes sense if `general.install.deployLdap` is enabled
- similarly, enabling an external secret for `isvdicerts` is only effective if ISVDI is deployed by the Helm chart (`general.install.deployIsvdi`)
- setting `pgcerts` and `pgcreds` to `true` will have no effect unless `general.install.deployDb` is also enabled

The following fixes and improvements are also included:
- `vault-setup.sh`: compatibility with very old version of `grep`, such as GNU 3.6
- `extract-config-response.sh`: fix dbUpgrade for postgres (`generate dbConfigResponse.tablespace.location.*` on upgrade)

## 2.3.2 (2026-02-26)

This version adds enhancements geared towards the ability to deploy multiple environments (such as DEV, TEST or PROD) from a single directory structure rather than having to use separate directories for each environment. Similarly, the divergence between environment specific Git branches is also reduced.

Reworked logic for retrieving x509 certificates:
- use optional setting `general.install.certDir` in `values-config.yaml` to override the certificate directory
- default to `config/certs` if explicit setting is absent
- consistently use a named template to create glob pattern for matching files within the certificate directory

The Argo CD application manifest sample has been updated to demonstrate how Git commit hash can be injected by Argo CD, in the same format `--set revision=$(git log -n 1 --pretty=format:%h)` would do when using `helm` from the command line (which is already documented in README).

Minor fixes and documentation updates are also included.

## 2.3.1 (2026-02-19)

This version ships templates which deploy product version 11.0.1.1_IF1.

Additionally, minor fixes and documentation updates are included.

## 2.3.0 (2026-02-12)

This version adds chart and version control metadata to the K8s namespace and addresses a compatibility issue with symlinks.

Following annotations are generated for the namespace during template rendering:
- `helm.sh/chart`: chart name and version
- `app.kubernetes.io/version`: version of the product the Helm chart deploys
- `version-control/revision`: revision deployed (e.g. Git commit hash)

These annotations provide extra visibility into the last deployed desired state.

Further, `config` and `data` symlinking is switched, that is, the real folders are now the ones within the `argo` directory and symlinks pointing to these are created under `starterkit`. The purpose of this change is compatibility with hardened Argo CD/Helm where symlinks pointing outside the chart directory are not followed by `.Files.Glob` Helm function.

Additionally, minor fixes and documentation updates are included.

## 2.2.5 (2026-01-28)

This version enables deployment of the K8s namespace and the image pull secret.

Prior to this version, the K8s namespace resource and the image pull secret `regcred` had to be created manually, upfront.

Helm templates will now deploy (create and sync) the namespace with all annotations required for pod security admission control.

Image pull secret `regcred` is assumed to be present and externally managed when `general.install.externalSecret.regcred` is set to `true` in `values-config.yaml`, in this case, the templates will not create or alter this resource (also see Vault integration via External Secrets introduced in 2.1.2). Alternatively and by default, `regcred` is generated via a special Helm template:
- supports multiple repos in the same Secret with separate credentials for each
- input uses the structure of dockerconfigjson, but without the redundant `auth`
- `auth` properties will be dynamically injected for all repo entries
- sample config provided for IBM Container Registry and local repo, see `regcred.yaml`
- abort with an appropriate error message if no repo entry is configured

## 2.2.4 (2026-01-14)

This version ships templates for upstream version 11.0.1.1 and includes documentation updates.

Office 365 Email-based Approval is a new upstream feature which can be configured in `values-config.yaml` via the same options the `configure.sh` script of the original starterkit would create when generating `config.yaml`:
- `monitoring.enabled` (defaults to false)
- `user.id` which defines the UPN or email address to be used
- `tenant.id` to define the directory (tenant) ID of the Azure AD organization
- `client.id` and `client.secret` from the Azure AD app registration
- `scan.interval.minutes` (defaults to 30)

In addition to what the original starterkit supports, the following extra options allow finer control of the Microsoft Graph API:
- `graph.token.endpoint` specifies the token endpoint template where %s will be replaced with tenant ID, the value defaults to https://login.microsoftonline.com/%s/oauth2/v2.0/token
- `graph.messages.endpoint` defines the messages endpoint template where %s will be replaced with user principal name, it defaults to https://graph.microsoft.com/v1.0/users/%s/mailFolders/inbox/messages
- `graph.user.agent` allows to override the User-Agent header for HTTP requests to Microsoft Graph, defaults to "IVIG-EmailApproval/1.0"

## 2.2.3 (2026-01-01)

This version ships several enhancements.

The script `vault-setup.sh` can be used create `secrets.yaml` with random generated passwords and a random 128 bit Data Encryption Key. Generated passwords consist of 16 characters from the base64 alphabet to avoid issues with special characters. Password complexity rules of the middleware components are considered, specifically, the LDAP admin password is randomly generated until it fulfills the following password policies: minLength 8, minAlpha 2, minOther 2, maxRepeated 2. This script is geared towards developers who need to quickly setup a reasonably secure development environment, but may be useful during the initial setup of environments which prefer to manage secrets internally, or where secrets are later moved to an external vault such as HashiCorp Vault.

The utility `extract-config-response.sh` is added to both the main containers of both `isvgimconfig` and `isvgim`. This script can be used either during initial setup of the data tier (once the LDAP and DB is already deployed) or in upgrade scenarios where schema updates and data transformations have to be applied. It recreates silent installer response files for initial data tier setup or upgrade by extracting configuration information from `data/erRole*.properties` files. While the original starterkit requires configuration data - including sensitive data - to be stored in cleartext in `config.yaml` and erased at a specific point of the installation process once the above mentioned property files are generated, our declarative approach ensures the correct property files are available from the beginning, and the input required by `dbConfig.sh` and `ldapConfig.sh` is extracted from these sources.

Minor usability improvements and fixes:
- fix `database.tablespace.location.indexes` in `enRoleDatabase.properties`
- remove trailing whitespace at the end of lines in `data-tpl/*.properties`
- remove trailing whitespace at the end of lines of some other Helm templates
- replace tabs by 4 spaces in `data-tpl/*.properties` so configmap can use block string
- reorganize config maps storing extra logic for the init container and utility scripts

## 2.2.2 (2025-12-12)

This version brings the ability to setup x509 certificates.

The `cert-util.sh` script is added to create, renew and list certificates for a configurable set of components. The structure of the certificates is intentionally kept compatible with the original starterkit, but the logic for managing certificates has been externalized, it does not run within the container.

The logic is implemented such that existing cryptographic keys and certificate signing requests are reused when creating or renewing certificates.

Subject alternate names (domain names) are configured according to the requirements of each component, inline with how the original starterkit would create certificates.

This script is intentionally decoupled and self-contained, it does not have dependencies other than `bash` and `openssl`.

Another script, `cert-setup.sh` is included to auto-detects the part of configuration that is relevant for certificates, once `values.yaml` and `values-config.yaml` have already been adjusted. In particular, it will retrieve the K8s namespace from `values.yaml`, collect extra hostnames (which should be added to the certificate of IVIG server) and the list of optional components to be deployed from `values-config.yaml`. This script, after collecting the information required, will invoke `cert-util.sh` to create certificates, and after that, to list the details of the certificates created.

Elliptic Curve prime256v1 keys and certificates are created for the following when `cert-setup.sh` is run:
- `isvgimRootCA`
- `isvgim`
- `mq`
- `isvdi` if `general.install.deployIsvdi` is enabled
- `isvd` if `general.install.deployLdap` is enabled
- `pgsql` if `general.install.deployDb` is enabled

While `cert-setup.sh` is intended to be a convenient "one-click" tool to setup a new environment without specifying any input parameter, it is not as robust and versatile as `cert-util.sh` which comes with a rich set of commandline options that allow finer-grained control of the behavior. Of course, due to project-specific requirements one may have to create and manage certificates via alternative means, in which case these two scripts might serve as reference or inspiration.

## 2.2.1 (2025-11-26)

This version enables optional deployment of DB and LDAP components.

The flags controlling these options and the configuration of the components are intentionally kept compatible with the original starterkit. These components are intended for non-production use.

Deployment of PostgreSQL DB is optional, controlled in `values-config.yaml` via the same flag `general.install.deployDb` the original starterkit uses, and is disabled by default. When enabled, a single server will be deployed to the target namespace and configured for SSL connections.

Improvements to DB setup logic in `db/primary_init_script.sh`:
- fix timestamp bug which reused the timestamp captured at start
- add logic to create data and index directories if these do not exist
- fix userid case sensitivity bug via proper quoting at the right place
- replace tabs with spaces display well when in a configmap

Deployment of LDAP is also optional, disabled by default and enabled via the flag `general.install.deployLdap`, respectively. License information has to be provided in `values-config.yaml` via `general.license.ldapKey` and `general.license.accepted`, just like with the original starterkit, and will be dynamically inserted into `ldap_config.yaml` in the appropriate format. A single instance will be deployed to accept SSL connections from IVIG.

## 2.2.0 (2025-11-14)

This version implements a more secure but at the same time also more convenient approach to protecting sensitive data.

IVIG encrypts sensitive data in property files and also in LDAP via AES, the key used for data encryption is stored in a JCEKS keystore, which is password protected. (Technically, both the keystore and the key entry within it is protected with the same password.) After initial configuration, this password is stored in obfuscated form in the binary file `encryptionKey.properties`. Version 11 introduces another level of encryption - the data encryption key itself is randomly generated during initial configuration and before being stored to the keystore, another randomly generated AES key is used to encrypt the data encryption key. This key encrypting key (KEK) is stored in an obscurely named subdirectory in a file named `masterKey.key`.

The original starterkit requires all these files and directories to be stored under the `data` directory, which would be typically put under version control...

Key benefits of the alternative approach implemented here:
- eliminates the need to store `encryptionKey.properties` which contains the obfuscated keystore password
- does not require KEK (`kek*/masterKey.key`) to be put under version control at all
- does not even store the JCEKS keystore in Git
- integrates well with an external vault for securely storing the actual data encryption key (DEK)
- uses a dynamically generated random keystore password (which changes on each restart of the container)
- encrypts DEK with a random KEK which also changes whenever the container is restarted
- securely injects the DEK dynamically into the keystore, in a well isolated manner before the main container starts
- ensures backward compatibility: if a keystore is supplied via a K8s secret, it is used in the traditional way along with the master key and `encryptionKey.properties` stored in the same K8s secret

Further, this version also delivers minor optimizations and enhancements to init containers.

## 2.1.4 (2025-10-20)

This version ships templates for upstream version 11.0.1.0 and includes minor documentation updates.

## 2.1.3 (2025-09-25)

This version moves the credential injection and data folder initialization logic into initcontainers of both the `isvgimconfig` pod and the main application `isvgim`.

Initcontainers run when the deployment/stateful set is started and terminate once the initialization task is accomplished. The initialized data folder (containing the preconfigured property files with sensitive data encrypted) is copied to an ephemeral (non-persistent) volume shared by the initcontainer and the main container. Once the initcontainer terminates, the main container is started, which takes configuration data from the shared ephemeral volume.

This encapsulation of the initialization logic serves two purposes: ease of maintenance and security hardening. Ease of maintenance is realized through simpler, leaner main containers with reduced amount of references to other K8s resources, and the fact that each container focuses on one particular task. Hardening happens by eliminating the need to expose sensitive data via environment variables within long running containers and thereby decreasing the attack surface (environment variables cannot be deleted within the lifecycle of a given container).

## 2.1.2 (2025-09-16)

This version introduces following features:
- Vault integration via External Secrets (optional)
- Deployment of ISVDI optional, controlled via the same flag `general.install.deployIsvdi` the original starterkit uses

Interoperability with Vault is achieved via the use of External Secrets. The External Secrets Operator interacts with [HashiCorp Vault](https://www.vaultproject.io/), [IBM Cloud Secrets Manager](https://www.ibm.com/cloud/secrets-manager) or external secret management systems like [AWS Secrets Manager](https://aws.amazon.com/secrets-manager/), [Google Secrets Manager](https://cloud.google.com/secret-manager), [Azure Key Vault](https://azure.microsoft.com/en-us/services/key-vault/), [CyberArk Conjur](https://www.conjur.org/).

The optional Vault integration can be configured via `general.install.externalSecret` selectively for MQ, OIDC and platform credentials, and is disabled by default.

Making the deployment of ISVDI optional demonstrates how the chart's content can be modularized without the additional complexity of using Helm subcharts. The flag controlling this option is intentionally kept compatible with the original starterkit.

This version also includes minor cosmetic changes to improve readability/user experience.

## 2.1.1 (2025-09-08)

This version includes reworked logic for generating reduced (post-install) `config.yaml` in `isvgimconfig` configmap.
- deprecates `config/config.yalm` and dynamically created one based on `values-config.yaml`
- support for OICD via `oidc` section in `values-config.yaml`
- support for liberty metrics, encryption flags, truststore and keystore via `server` section in `values-config.yaml`

This version bases on Helm templates of upstream version 11.0.0.1_IF1

## 2.1.0 (2025-09-02)

This version uses Helm templates to dynamically render property files in the data folder:
- enRole.properties
- enRoleDatabase.properties
- enRoleLDAPConnection.properties
- enRoleMail.properties

These templates are stored in `data-tpl` folder. Other files can be placed into the data folder and will be used to generate configmaps the same way as before, these are not treated as templates.

Platform credentials are not stored to any template under data-tpl. (And should not be stored under version control at all...) The respective properties are left empty. Sensitive data is injected dynamically before `initIMContainer.sh` runs and stored to the property files within the container in an encrypted form. Credential injection applies to the following:
- enrole.appServer.systemUser.credentials in enRole.properties
- enrole.appServer.ejbuser.credentials in enRole.properties
- database.db.adminPwd in enRoleDatabase.properties
- database.db.password in enRoleDatabase.properties
- java.naming.security.credentials in enRoleLDAPConnection.properties
- mail.smtp.auth.password in enRoleMail.properties

License keys are preferably also not hardcoded in files, but at the same time it is expected that IVIG can be deployed automatically. License keys and other project-specific configuration can be passed via `values-config.yaml` in a format which is a subset of the format used by `config.yaml`.

The file `config.yaml` needs to exist in its reduced form (post-installation form) for declarative deployment and is preferred not to contain any sensitive data in the form it is stored in Git. Therefore, activation key is dynamically substituted by the templating engine. Any configuration option currently not covered by `values-config.yaml` can be manually added to `config.yaml`.

## 2.0.2 (2025-08-15)

This version attempts to be as close to the original StarterKit as possible, but provide the ability to deploy from Git, with Helm only.
- uses the starterkit as a starting point, maintaining as much compatibility as possible (a subset of the original folder structure is used)
- all modifications are contained in a folder named `argo`
- include the `config` and `data` folder as-is, via symlinks
- reuse as many existing template as possible, via symlinks under `argo/templates`
- eliminates tarballs hardcoded in Helm templates e.g. configmaps isvgimks and isvgimdata
- eliminate the usage of any script which generates Helm templates 'on the fly' such as `createConfigs.sh`
- eliminate the `yaml` folder completely
- the `bin` folder is retained in its original version but is never used

This version bases on Helm templates of upstream version 11.0.0.1
