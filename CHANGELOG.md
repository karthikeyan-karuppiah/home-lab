# Changelog

## [1.10.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.9.0...v1.10.0) (2026-12-31)


### Features

* **ci:** putting the Traefik local plugin and end-to-end ingress checks on hold until Traefik code is commited ([8f6afa4](https://github.com/karthikeyan-karuppiah/home-lab/commit/8f6afa468d4fe83841caafe48e4262634925dd24))
* **ci:** upgrade smoke tests with --wait polling and end-to-end Traefik checks ([a7dc10c](https://github.com/karthikeyan-karuppiah/home-lab/commit/a7dc10c7f7f34bd35f9a80265ae6b222196935dd))
* **ingress:** configure Traefik v3 reverse proxy ([999c31f](https://github.com/karthikeyan-karuppiah/home-lab/commit/999c31fdb92edfc1c5feec86b6cf75a9eea822f1))
* **ingress:** Replace secrets.enc.env with binary-encrypted cf_dns_api_token.enc via Compose secrets ([43d6582](https://github.com/karthikeyan-karuppiah/home-lab/commit/43d6582dd8cfebf355a9b99c9b81b9db308f5765))
* **media:** add hardened bonob Sonos SMAPI bridge for Navidrome ([afb8169](https://github.com/karthikeyan-karuppiah/home-lab/commit/afb8169b9c4518ef50d223a9ddc1150f547ed481))
* **network:** add hardened Traefik v3 reverse proxy stack (ADR-004) ([cfe223f](https://github.com/karthikeyan-karuppiah/home-lab/commit/cfe223f714c4d4dbbfe7d342a0d04f635b1cf17b))
* **network:** add hardened Traefik v3 reverse proxy stack (ADR-004) ([8a5f115](https://github.com/karthikeyan-karuppiah/home-lab/commit/8a5f115d6f421b57c401d2c369c73262df224505))
* **network:** migrate internal domain to karthikeyan-home-lab.com wi… ([7f12ee4](https://github.com/karthikeyan-karuppiah/home-lab/commit/7f12ee458dfc77f49da0002d1ee1475536e1128b))
* **network:** migrate internal domain to karthikeyan-home-lab.com with wildcard TLS ([ffd9414](https://github.com/karthikeyan-karuppiah/home-lab/commit/ffd941495c7df116df830d9a092e6d24c53a1fd3))
* **network:** replace Nginx Proxy Manager with Traefik ([c338a13](https://github.com/karthikeyan-karuppiah/home-lab/commit/c338a137f5e2b3be004b956c3d6212f657c9cf46))
* **observability:** add continuous synthetic probing and security st… ([757b078](https://github.com/karthikeyan-karuppiah/home-lab/commit/757b078a6ef7e4addd02e59c34078eff5ec24238))
* **observability:** add continuous synthetic probing and security stream dead-man's switch ([0b41801](https://github.com/karthikeyan-karuppiah/home-lab/commit/0b41801d3f35f6231e454cee0f1ddf578ebf5517)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)
* **observability:** add declarative Grafana contact points and alert… ([5b0a0ec](https://github.com/karthikeyan-karuppiah/home-lab/commit/5b0a0ec64f6377d4ba22371eeae1426a17470fb2))
* **observability:** add declarative Grafana contact points and alerting guide ([094da67](https://github.com/karthikeyan-karuppiah/home-lab/commit/094da67d9155c42fabe8251cf3699cc8b9899522))
* **observability:** add structured incident notification template an… ([17d9ae2](https://github.com/karthikeyan-karuppiah/home-lab/commit/17d9ae23bd3a3e1354592282a01bd0bcce6f526f))
* **observability:** add structured incident notification template and policy docs ([15e6491](https://github.com/karthikeyan-karuppiah/home-lab/commit/15e6491b1f778533f7d0cb34c7d8acbe1a00fa83))
* **observability:** provision declarative grafana-ntfy contact point and default routing policy ([beda9a4](https://github.com/karthikeyan-karuppiah/home-lab/commit/beda9a4f80cd5f6b24a7ca9a4cdc549af91732f0))
* **observability:** provision infrastructure health dashboard and ad… ([f1b1b0e](https://github.com/karthikeyan-karuppiah/home-lab/commit/f1b1b0e2983ab01c5d2ab009f22f5d5b69673dd8))
* **observability:** provision infrastructure health dashboard and add ADR-011 runbook ([303ea70](https://github.com/karthikeyan-karuppiah/home-lab/commit/303ea701b80a5a87cc430b35a6042c3b45c83f43))
* **policy:** add Conftest Rego guardrails, unit tests, and CI checks ([7d5a1ec](https://github.com/karthikeyan-karuppiah/home-lab/commit/7d5a1eca84bf1bc6c73c7374dd9d61e618384a89))
* **policy:** add Conftest Rego guardrails, unit tests, and CI checks ([5085200](https://github.com/karthikeyan-karuppiah/home-lab/commit/50852002c78e1e4de81464d45ccbe281830d9871))
* **security:** add runtime Docker daemon audit event watcher and Gra… ([27870a9](https://github.com/karthikeyan-karuppiah/home-lab/commit/27870a908f6e44bccfc8cde6d118188b6567faee))
* **security:** add runtime Docker daemon audit event watcher and Grafana alerting (ADR-010) ([4f579ae](https://github.com/karthikeyan-karuppiah/home-lab/commit/4f579ae45db5df14b1bd87802232236e9ffc4e5e)), closes [#52](https://github.com/karthikeyan-karuppiah/home-lab/issues/52)
* **telemetry:** add self-hosted ntfy and grafana-ntfy alerting stack ([40256a6](https://github.com/karthikeyan-karuppiah/home-lab/commit/40256a60a600063b6d5a60b99d9c0e73b64a2b90))
* **telemetry:** add self-hosted ntfy and grafana-ntfy alerting stack ([287527c](https://github.com/karthikeyan-karuppiah/home-lab/commit/287527c317d71b613af877f8ec0f9d73972ca20a)), closes [#53](https://github.com/karthikeyan-karuppiah/home-lab/issues/53)
* **traefik:** add local request-id middleware plugin, ACME staging override, and e2e ingress checks ([d26bcad](https://github.com/karthikeyan-karuppiah/home-lab/commit/d26bcad966d5eefccdc45d1f2d1bc2f8b88536f6))
* **traefik:** enforce strict edge security controls and expand CI verification suite ([2c4c32a](https://github.com/karthikeyan-karuppiah/home-lab/commit/2c4c32a182a03ee626a761cc6c678351e569fef6))
* **traefik:** migrate reverse proxy to Traefik v3 with Cloudflare DNS-01 TLS and CI validation ([f3478d8](https://github.com/karthikeyan-karuppiah/home-lab/commit/f3478d800e2eb2d78f1289d15e3fb0b3f65fc8b1))


### Bug Fixes

* **auth:** correct authelia_url, default_redirection_url, and domain … ([758e418](https://github.com/karthikeyan-karuppiah/home-lab/commit/758e418fd95771964179ffa3be4a4fc288ff6706))
* **auth:** correct authelia_url, default_redirection_url, and domain matcher ([32a4877](https://github.com/karthikeyan-karuppiah/home-lab/commit/32a48773141ded5bbb2c9720589e8d07957f5508))
* **auth:** set distinct auth and music subdomains in authelia config ([08d2cb9](https://github.com/karthikeyan-karuppiah/home-lab/commit/08d2cb9157fa4556e2679e224644d396d20c8e35))
* **auth:** set distinct auth and music subdomains in authelia config ([12d8efe](https://github.com/karthikeyan-karuppiah/home-lab/commit/12d8efe1c06e51d526e4c89c9c3613cde3153290))
* **ci:** bind NAS static IP alias to runner loopback interface for smoke tests ([22b08df](https://github.com/karthikeyan-karuppiah/home-lab/commit/22b08df5664d9f5d7ea3eb713d74a5581ff843c9))
* **ci:** boot nginx-proxy-manager first and pin mock test image digest ([39c06de](https://github.com/karthikeyan-karuppiah/home-lab/commit/39c06dee111a828d7832240114e902c3e96af778))
* **ci:** boot observability stack before Traefik to preserve Compose network labels ([e206800](https://github.com/karthikeyan-karuppiah/home-lab/commit/e206800e8f2a04717680b8871705afcef41ef31e))
* **ci:** deduplicate rego policy rules and create socket-proxy network ([6c5a8dd](https://github.com/karthikeyan-karuppiah/home-lab/commit/6c5a8ddcbb2a79587f9c829e73975c51e4531aca))
* **ci:** disable systemd-resolved stub listener to free port 53 for blocky ([f32bd48](https://github.com/karthikeyan-karuppiah/home-lab/commit/f32bd486905283e2c8c4c670c4a18c2da8b5a407))
* **ci:** ensure port 53 is released before starting Blocky ([c16ff3e](https://github.com/karthikeyan-karuppiah/home-lab/commit/c16ff3ebc5228edef38998dc7aa8460a9f44baa1))
* **ci:** escape newline characters in resolved.conf printf within smoke-test workflow ([78dd242](https://github.com/karthikeyan-karuppiah/home-lab/commit/78dd242f20aee2bb7cc03d587faf4c744aec4c20))
* **ci:** mock plaintext authelia users_database for smoke-test startup ([43529de](https://github.com/karthikeyan-karuppiah/home-lab/commit/43529de7dd483b72cb5c613e46853609b791f622))
* **ci:** pass metrics entrypoint address to Traefik healthcheck CLI ([d079ce3](https://github.com/karthikeyan-karuppiah/home-lab/commit/d079ce3b2420ce0cdb82cd527f97abb6f49dc735))
* **ci:** point ACME_CA_SERVER to Let's Encrypt staging directory URL ([3f87878](https://github.com/karthikeyan-karuppiah/home-lab/commit/3f878780f798bffbcb225b2e102f901cdd4f7b73))
* **ci:** pre-create external proxy docker network in smoke-test job ([d72c4fb](https://github.com/karthikeyan-karuppiah/home-lab/commit/d72c4fb57283fdfd83cca4a06e30126e959d440e))
* **ci:** pre-create observability_default network before booting Traefik ([6fad528](https://github.com/karthikeyan-karuppiah/home-lab/commit/6fad528f111053bd62eb37a49ec1beaba93abd7f))
* **ci:** register CI wildcard certificate as default TLS store fallback ([107a6cc](https://github.com/karthikeyan-karuppiah/home-lab/commit/107a6cc393b66d37323de80fd55ce8dd6d209c2a))
* **ci:** register CI wildcard certificate via standalone ci-certs.yml ([e58b9bb](https://github.com/karthikeyan-karuppiah/home-lab/commit/e58b9bbaf3ef5f6f01cb78c4967218f7fdcdb296))
* **ci:** remove stray blank line breaking env generation pipeline ([483ab1a](https://github.com/karthikeyan-karuppiah/home-lab/commit/483ab1ac30e14988cb073138eac98e6e8bffddf3))
* **ci:** repair Conftest release download URL ([f71ec2b](https://github.com/karthikeyan-karuppiah/home-lab/commit/f71ec2b85a1017e98ce9588732a5994f0bdde6bd))
* **ci:** seed CI wildcard TLS certificate and SNI resolution for Traefik smoke tests ([3cc0316](https://github.com/karthikeyan-karuppiah/home-lab/commit/3cc0316e60a1d7e754d4941b91595ea433d728ba))
* **ci:** specify explicit compose paths and seed configs in smoke-test job ([bd82be3](https://github.com/karthikeyan-karuppiah/home-lab/commit/bd82be3bc62479c10bdc9f1bbe2c4c9d2c881c31))
* **ci:** stop systemd-resolved and set static resolv.conf to free port 53 ([35a4bd2](https://github.com/karthikeyan-karuppiah/home-lab/commit/35a4bd269d71591873b6386817502c624235f359))
* **ci:** sync smoke test volume paths, secrets, and Traefik header checks ([1996fa4](https://github.com/karthikeyan-karuppiah/home-lab/commit/1996fa40f4aa2df5e7e4162885f4ea815b1d5177))
* **ci:** target nginx-proxy-manager and boot socket-proxy in smoke tests ([619be40](https://github.com/karthikeyan-karuppiah/home-lab/commit/619be40970494cda0f033851c78c7a773e3c9652))
* **ci:** write ci-certs.yml to Traefik mounted dynamic config directory ([7175059](https://github.com/karthikeyan-karuppiah/home-lab/commit/7175059a56c2f0c26acbd9b0964b39c04bfb658a))
* **grafana:** organize provisioned dashboards into expected subfolders ([ea3eecf](https://github.com/karthikeyan-karuppiah/home-lab/commit/ea3eecfeeb5b6b17ca2c69e047268fa19ea1dce3))
* **grafana:** organize provisioned dashboards into expected subfolders ([eb72b74](https://github.com/karthikeyan-karuppiah/home-lab/commit/eb72b744e71f9ac97027c14994ac865fb2a6d095))
* **media:** set bonob BNB_URL subdomain/port and disable server-side discovery ([d65c042](https://github.com/karthikeyan-karuppiah/home-lab/commit/d65c042eae691c1952e7f8f7240b606b4dedf96e))
* **observability:** aggregate probe_success by instance and job for G… ([f1b5d92](https://github.com/karthikeyan-karuppiah/home-lab/commit/f1b5d92c3a44b18a4fa84d833ca54a1be587bfe8))
* **observability:** aggregate probe_success by instance and job for Grafana threshold labels ([9ac5584](https://github.com/karthikeyan-karuppiah/home-lab/commit/9ac5584d8d5f5a8e9a899ff24612eb894453e24f)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)
* **observability:** attach blackbox-exporter to observability_default network ([c5c747b](https://github.com/karthikeyan-karuppiah/home-lab/commit/c5c747b647daede1cb0c6846d9894798888092ca)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)
* **observability:** attach blackbox-exporter to observability_default… ([dccba0d](https://github.com/karthikeyan-karuppiah/home-lab/commit/dccba0d8be02503f712638e665900e84a69f75ca))
* **observability:** attach docker-event-watcher to proxy network for … ([40ad2a6](https://github.com/karthikeyan-karuppiah/home-lab/commit/40ad2a6f463ade18db422269644e1345922a272d))
* **observability:** attach docker-event-watcher to proxy network for Alloy discovery ([5615dbd](https://github.com/karthikeyan-karuppiah/home-lab/commit/5615dbdf1fa3027d37458986da497de18d09dc9a))
* **observability:** define missing grafana_security_alerts config in … ([fa91453](https://github.com/karthikeyan-karuppiah/home-lab/commit/fa914531e85da2f758ea13a466b2104c484bfeee))
* **observability:** define missing grafana_security_alerts config in compose ([538a3a9](https://github.com/karthikeyan-karuppiah/home-lab/commit/538a3a9ce564d26264259fea0951076c754f28c7))
* **observability:** exclude authelia and wg-easy healthcheck probes f… ([493eadc](https://github.com/karthikeyan-karuppiah/home-lab/commit/493eadcc0e501560b40ae38e42d64dd3b6ba20d1))
* **observability:** exclude authelia and wg-easy healthcheck probes from exec alerts ([ddc7167](https://github.com/karthikeyan-karuppiah/home-lab/commit/ddc7167e7aec9f898a2078ad8553eff19553cacb))
* **observability:** remove healthcheck from docker-event-watcher to p… ([04014c9](https://github.com/karthikeyan-karuppiah/home-lab/commit/04014c902c0dea9caa353aff8a02e809330f58ba))
* **observability:** remove healthcheck from docker-event-watcher to prevent exec alert noise ([eb408e6](https://github.com/karthikeyan-karuppiah/home-lab/commit/eb408e617457d4c37427b60ba1b9e76d71fcee18))
* **observability:** replace placeholder Loki datasource UID in security alerts ([a598c9a](https://github.com/karthikeyan-karuppiah/home-lab/commit/a598c9a8ccea1f16e7a0252e2b50f5c92123f930))
* **observability:** return all probe_success series in synthetic-prob… ([32878b8](https://github.com/karthikeyan-karuppiah/home-lab/commit/32878b897a028258346e5678c0933c367c92f820))
* **observability:** return all probe_success series in synthetic-probe-down query ([25f4028](https://github.com/karthikeyan-karuppiah/home-lab/commit/25f4028f1f7e711b0d5d57c99619a32211850c47)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)
* **observability:** use instant Loki queries and noDataState OK in se… ([96f716e](https://github.com/karthikeyan-karuppiah/home-lab/commit/96f716e4b5d57f69c98261d6020cd8a9af4019a7))
* **observability:** use instant Loki queries and noDataState OK in security alerts ([8c5b044](https://github.com/karthikeyan-karuppiah/home-lab/commit/8c5b044e0dcdf741ec3cf7eac2ca5137d6f38a0f))
* **policy:** handle string volumes cleanly in Rego mount path extraction ([4c580ed](https://github.com/karthikeyan-karuppiah/home-lab/commit/4c580ed5fd6ab6bcaf49a70838cf35d94a4406d3))
* **policy:** restore rego rules in policy/compose.rego instead of duplicate tests ([f9fd714](https://github.com/karthikeyan-karuppiah/home-lab/commit/f9fd7140e7395f078477c60984640aa5e5bf3281))
* **security:** aggregate runtime alert series with sum by to prevent … ([ff3c0f0](https://github.com/karthikeyan-karuppiah/home-lab/commit/ff3c0f09a6736cb11721ceff333306a169001638))
* **security:** aggregate runtime alert series with sum by to prevent duplicate labels ([027a7a4](https://github.com/karthikeyan-karuppiah/home-lab/commit/027a7a4f0be6352dbbc5d03e9170309f3071718e))
* **security:** exclude healthcheck exec probes and update Loki UID in runtime alerts ([fedf708](https://github.com/karthikeyan-karuppiah/home-lab/commit/fedf708fb1583f4bf9380825fb4a026e3594f2da))
* **security:** exclude healthcheck exec probes and update Loki UID in… ([8a217d2](https://github.com/karthikeyan-karuppiah/home-lab/commit/8a217d2e6c1f7e48e2ec87a2f8c0a2eb86e882cc))
* **security:** exclude wg-easy healthcheck probes and set repository … ([b566a94](https://github.com/karthikeyan-karuppiah/home-lab/commit/b566a94e2261f5f229b086bb097f7106ed0cfcf7))
* **security:** exclude wg-easy healthcheck probes and set repository runbook URL ([17efe6a](https://github.com/karthikeyan-karuppiah/home-lab/commit/17efe6a8ea91a6e901654a06b2e0880f71cde3ba))
* **security:** use provisioned loki UID and exclude blocky healthchec… ([3e51650](https://github.com/karthikeyan-karuppiah/home-lab/commit/3e51650c0a9f6047e0741b9c767ff5f57d5d352f))
* **security:** use provisioned loki UID and exclude blocky healthchecks in runtime alerts ([05f62da](https://github.com/karthikeyan-karuppiah/home-lab/commit/05f62da78097cdaf87c1f9883322052db5988daf))
* **services:** update configurations for navidrome, wg-easy, and auth… ([e4bb33a](https://github.com/karthikeyan-karuppiah/home-lab/commit/e4bb33af677f8e8dcffca88eec83351086041f0c))
* **services:** update configurations for navidrome, wg-easy, and authelia ([06787e1](https://github.com/karthikeyan-karuppiah/home-lab/commit/06787e103d2ee77175928f697de6ebdb806d09b2))
* **telemetry:** authenticate grafana-ntfy using dedicated grafana-bot user password ([4850950](https://github.com/karthikeyan-karuppiah/home-lab/commit/48509509f06ed61e80322423bdf3b0383d7f9f37))
* **telemetry:** authenticate grafana-ntfy using dedicated grafana-bot… ([0328d7f](https://github.com/karthikeyan-karuppiah/home-lab/commit/0328d7f9e56051754319941c38a6e18533246143))
* **telemetry:** rename secret key from NTFY_TOKEN to NTFY_PASSWORD ([2f9689f](https://github.com/karthikeyan-karuppiah/home-lab/commit/2f9689fedd3103f4da38edc0b446ead2d7ac956b))
* **telemetry:** rename secret key from NTFY_TOKEN to NTFY_PASSWORD ([ff0c06d](https://github.com/karthikeyan-karuppiah/home-lab/commit/ff0c06d52899d7c4d3851679b05d298f99400ec1))
* **telemetry:** rename top-level compose secret to ntfy_password ([0214944](https://github.com/karthikeyan-karuppiah/home-lab/commit/02149445c641ad1475a6d4143301cb815332dbae))
* **telemetry:** rename top-level compose secret to ntfy_password ([29c4321](https://github.com/karthikeyan-karuppiah/home-lab/commit/29c43213b2568de1cf73fb209ffbf2e673a44b1c))
* **telemetry:** set ntfy basic auth username to tk for token authenti… ([fbc1317](https://github.com/karthikeyan-karuppiah/home-lab/commit/fbc1317ced0f8af9a8b79f75522d5c959a5530c5))
* **telemetry:** set ntfy basic auth username to tk for token authentication ([9d64ef6](https://github.com/karthikeyan-karuppiah/home-lab/commit/9d64ef67ccc406bc373072272279f77274def7c2))
* **telemetry:** use bearer token auth by omitting username in grafana-ntfy ([2b57d81](https://github.com/karthikeyan-karuppiah/home-lab/commit/2b57d81d2137f678ee9b6609c87f0ab5d1be1d68))
* **telemetry:** use bearer token auth by omitting username in grafana… ([19dac6e](https://github.com/karthikeyan-karuppiah/home-lab/commit/19dac6ef78cef7c6aeaaf984a0934763a6a5e2cb))
* the actions lock ([8729525](https://github.com/karthikeyan-karuppiah/home-lab/commit/8729525ce36ad4d2fc845913ab8242cefe7f3d30))
* the actions lock ([042f2be](https://github.com/karthikeyan-karuppiah/home-lab/commit/042f2bee8bef1c02d9f7604ae63d754cad649893))
* **traefik:** apply secure-headers-strict after authelia ForwardAuth ([c5bc12f](https://github.com/karthikeyan-karuppiah/home-lab/commit/c5bc12f451ce4eec1edaed7dd715a7c4202bbe8d))
* **traefik:** emit Strict-Transport-Security via customResponseHeaders ([0bce0f0](https://github.com/karthikeyan-karuppiah/home-lab/commit/0bce0f0f0c4e0458b84b9862e3983fa88edfcc0d))
* **traefik:** enable forceSTSHeader in security headers middlewares ([52b3585](https://github.com/karthikeyan-karuppiah/home-lab/commit/52b3585cb0935d42c3383696f856ca199a9a9142))
* **traefik:** enforce X-Frame-Options DENY on strict admin routers ([8ef1404](https://github.com/karthikeyan-karuppiah/home-lab/commit/8ef14046fd9daabf4ffbe156e55cfa8de178151a))
* **traefik:** migrate Cloudflare DNS-01 secret to SOPS-decrypted secr… ([95081c0](https://github.com/karthikeyan-karuppiah/home-lab/commit/95081c0181a95030fd241a6b5a7ac83db7455803))
* **traefik:** migrate Cloudflare DNS-01 secret to SOPS-decrypted secrets.enc.env ([e0267b9](https://github.com/karthikeyan-karuppiah/home-lab/commit/e0267b90fcc8f442df5107eed5a9fa55c7014b83))
* **traefik:** migrate Cloudflare DNS-01 secret to SOPS-decrypted secrets.enc.env ([80d3569](https://github.com/karthikeyan-karuppiah/home-lab/commit/80d3569c58ab58390d32046e885702a4ffb4f6e1))
* **traefik:** override default TLS options to enforce sniStrict and post-quantum TLS 1.3 globally ([89ec961](https://github.com/karthikeyan-karuppiah/home-lab/commit/89ec96179a8165b2f88508498ed2049fa522daff))
* **traefik:** pin image sha256 digest and Add traefik to Zero-Trust Port Matrix ([0a2c835](https://github.com/karthikeyan-karuppiah/home-lab/commit/0a2c8357808f36e6c0d4e6ba1d82ffd4f9789789))
* **traefik:** prevent entrypoint secure-headers from overwriting router X-Frame-Options: DENY ([d078ced](https://github.com/karthikeyan-karuppiah/home-lab/commit/d078cedae86969326964a484c64bb594bb832067))
* **traefik:** resolve external network dependencies and align socket-proxy network name ([caffa13](https://github.com/karthikeyan-karuppiah/home-lab/commit/caffa13a799a2a1d8147069dbadd7ff3e7410cd6))
* **traefik:** restore customResponseHeaders key in dynamic.yml ([122c7e5](https://github.com/karthikeyan-karuppiah/home-lab/commit/122c7e570e6d1d71aab6b96ed67f86eab45973f5))
* **traefik:** specify --ping.entryPoint=metrics in Traefik healthcheck ([c360b3b](https://github.com/karthikeyan-karuppiah/home-lab/commit/c360b3b8a4d0bde9b487cc130c689579c413dfdc))
* **yaml:** fix lint error ([a0c8083](https://github.com/karthikeyan-karuppiah/home-lab/commit/a0c80838eaf5542bf5d0d09470b6202d73515a05))


### Documentation

* **architecture:** add Blackbox Exporter synthetic probes and dead-man's switch to topology diagram ([d9eacfd](https://github.com/karthikeyan-karuppiah/home-lab/commit/d9eacfda4c2af33b4f39a322f34265dc4a834c3d)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)
* **architecture:** fix karthikeyan-home-lab.com URLs and cookie domain references ([2206075](https://github.com/karthikeyan-karuppiah/home-lab/commit/2206075a97d863a258c53c332b828bfa6a82ddb5))
* **architecture:** Fix karthikeyan-home-lab.com URLs and cookie domain references ([4910e96](https://github.com/karthikeyan-karuppiah/home-lab/commit/4910e96b8047f5aa2e4de70f530c65af8781e277))
* auto-sync service catalog and matrices ([121f277](https://github.com/karthikeyan-karuppiah/home-lab/commit/121f277a8fa8be01df11eca348b21cad6610248a))
* auto-sync service catalog and matrices ([46addde](https://github.com/karthikeyan-karuppiah/home-lab/commit/46addde79f10748cd47b41a74bebc47db954614b))
* auto-sync service catalog and matrices ([c56c22d](https://github.com/karthikeyan-karuppiah/home-lab/commit/c56c22d46ce3b95033bbcda2cf95f09a96c57660))
* auto-sync service catalog and matrices ([208fe1d](https://github.com/karthikeyan-karuppiah/home-lab/commit/208fe1d6614e285329d7334b8c732b17126e1a87))
* auto-sync service catalog and matrices ([3163e6c](https://github.com/karthikeyan-karuppiah/home-lab/commit/3163e6cff32700c084e8db415e6cffa3a35727ff))
* auto-sync service catalog and matrices ([ff1add8](https://github.com/karthikeyan-karuppiah/home-lab/commit/ff1add881d6634b2a9498aa917166dc5b0686960))
* auto-sync service catalog and matrices ([a410dbb](https://github.com/karthikeyan-karuppiah/home-lab/commit/a410dbbac9b4b721707ca4644aa8244e7cecb9a3))
* auto-sync service catalog and matrices ([91d364a](https://github.com/karthikeyan-karuppiah/home-lab/commit/91d364a410d97d6a3a21af47a465770727880b81))
* auto-sync service catalog and matrices ([627898e](https://github.com/karthikeyan-karuppiah/home-lab/commit/627898efc9b3d3f4b38a726ccd1c6d77cc1a7125))
* auto-sync service catalog and matrices ([94ca6fe](https://github.com/karthikeyan-karuppiah/home-lab/commit/94ca6fe6942985aa67c1fe41b4a0616a0d9bc031))
* auto-sync service catalog and matrices ([dce994a](https://github.com/karthikeyan-karuppiah/home-lab/commit/dce994a9e71b6ea6662c8c7392406e8e4f789273))
* auto-sync service catalog and matrices ([2ea2091](https://github.com/karthikeyan-karuppiah/home-lab/commit/2ea20918cb67ba986bb27e8349f792ec83fa1272))
* **security:** add runtime Docker security monitoring and config reference ([b43868e](https://github.com/karthikeyan-karuppiah/home-lab/commit/b43868e481bd5b1dcf73f09ddf43307b7f84b08a))
* **telemetry:** document ntfy mobile alerting architecture and ADR-008 ([789014b](https://github.com/karthikeyan-karuppiah/home-lab/commit/789014bb52c1c63c63a845ad4f4593ddfa29daaf))
* **telemetry:** document ntfy mobile alerting architecture and ADR-008 ([552ca9e](https://github.com/karthikeyan-karuppiah/home-lab/commit/552ca9ec11f653af409d60ec74caa02b7c8d1b12))
* **traefik:** add inline [SEC-HARDENING] traceability tags and edge security case study ([f821d78](https://github.com/karthikeyan-karuppiah/home-lab/commit/f821d78916fe74067fff2085edeeeed6d6bc8a51))
* **traefik:** updated comments ([fde9092](https://github.com/karthikeyan-karuppiah/home-lab/commit/fde9092da4987269ef1c4f4a4710cda6aba92dbb))


### Miscellaneous Chores

* **deps:** pin docker.io/docker docker tag to 851f91d ([aa3553c](https://github.com/karthikeyan-karuppiah/home-lab/commit/aa3553c52c3d23049ce85b0f92970c5598e875c0))
* **deps:** pin docker.io/docker docker tag to 851f91d ([674a3a2](https://github.com/karthikeyan-karuppiah/home-lab/commit/674a3a2be57cd428821b80b71b9c48d6b191a610))
* **deps:** pin wollomatic/socket-proxy docker tag to 3d825f6 ([dd186d7](https://github.com/karthikeyan-karuppiah/home-lab/commit/dd186d750765440f71b96eaecfc985cd805ab737))
* **deps:** pin wollomatic/socket-proxy docker tag to 3d825f6 ([527f6d3](https://github.com/karthikeyan-karuppiah/home-lab/commit/527f6d392d571a4bca66ca05b7825fa8a1e8b57c))
* **deps:** update grafana/grafana-oss docker digest to 5dad0df ([3b89e08](https://github.com/karthikeyan-karuppiah/home-lab/commit/3b89e08bd3845d3ebc6015a608e38a097773b8b9))
* **deps:** update grafana/grafana-oss docker digest to 5dad0df ([d1b6dee](https://github.com/karthikeyan-karuppiah/home-lab/commit/d1b6dee2d133da70f45afb908aaa45f5b048f9da))
* **media:** remove bonob Sonos SMAPI bridge in favor of native SMB/AirPlay ([c1898a7](https://github.com/karthikeyan-karuppiah/home-lab/commit/c1898a7d787f1f592d2970b2b3e18e972c25b817))
* **observability:** remove redundant contact-points.yaml and document Grafana config blueprints ([cd369f1](https://github.com/karthikeyan-karuppiah/home-lab/commit/cd369f1b2fc2c4d4d4b280d13800f4147217c04e)), closes [#87](https://github.com/karthikeyan-karuppiah/home-lab/issues/87)


### Code Refactoring

* **traefik:** standardize protected services on reusable ForwardAuth + security header chains ([f5f92a0](https://github.com/karthikeyan-karuppiah/home-lab/commit/f5f92a058e13360ea3bb27aab5379bcb1364390f))

## [1.9.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.8.1...v1.9.0) (2026-12-13)


### Features

* **observability:** add Loki job label and custom log dashboard ([0834a32](https://github.com/karthikeyan-karuppiah/home-lab/commit/0834a32d764c99c3f4d2fe0be0a9995e7cd21790))
* **security:** adopt wollomatic/socket-proxy for granular Docker API access ([4dc8260](https://github.com/karthikeyan-karuppiah/home-lab/commit/4dc8260397b74b8bb690d03422abd238955d7e56)), closes [#45](https://github.com/karthikeyan-karuppiah/home-lab/issues/45)
* **security:** adopt wollomatic/socket-proxy for granular Docker API… ([2360ce8](https://github.com/karthikeyan-karuppiah/home-lab/commit/2360ce8735d91a7bdd4645bfc69d4f10e54a0c41))


### Bug Fixes

* **auth:** grant SETUID and SETGID capabilities to Authelia for setpriv step-down! ([ccfae27](https://github.com/karthikeyan-karuppiah/home-lab/commit/ccfae2709fbd4419baa58acd0a6cb9baf2a1c53b))
* **auth:** migrate Authelia secrets.enc.env to Docker Secrets and harden containers ([997fa53](https://github.com/karthikeyan-karuppiah/home-lab/commit/997fa5324b2de71e81ce3c0c5a09730129eea0cc))
* **auth:** move user 999:999 from authelia to redis service ([b074d2f](https://github.com/karthikeyan-karuppiah/home-lab/commit/b074d2f7281b476ea1da66600e8fc557f6471ad4))
* **auth:** remove read_only rootfs from authelia to resolve startup check failure ([025e669](https://github.com/karthikeyan-karuppiah/home-lab/commit/025e6692c4f4a38fd312715dc75afc1dc7aba79b))
* **auth:** restore Doco-CD SOPS env_file decryption for Authelia ([693fcf1](https://github.com/karthikeyan-karuppiah/home-lab/commit/693fcf1bf705a65d59bbb6d9750802d849778706))
* **auth:** run authelia-redis as non-root user 999:999 to bypass setpriv under cap_drop ALL ([be3f578](https://github.com/karthikeyan-karuppiah/home-lab/commit/be3f578c13b6b932fc49a18c8662ad4b18a5980c))
* **auth:** safely export KEY=VALUE secrets in Authelia entrypoint wrapper ([5610fd7](https://github.com/karthikeyan-karuppiah/home-lab/commit/5610fd7a564a0d137a6cfb9a42c65955425f9f4f))
* **doco-cd:** resolve duplicate socket-proxy name and keep deployment order ([fb14cc7](https://github.com/karthikeyan-karuppiah/home-lab/commit/fb14cc75428861fde54be3ada0e3b866286a1bad))
* **dococd:** Added missing yaml seperator ([97c873f](https://github.com/karthikeyan-karuppiah/home-lab/commit/97c873fdaf61d50b6dfd5be8599426f77b2f98e7))
* **gitops:** remove explicit deployments block from .doco-cd.yaml ([6c299fc](https://github.com/karthikeyan-karuppiah/home-lab/commit/6c299fc72005bbeed51f136e10304f4bf438b4a7))
* **observability:** migrate Grafana password to file secret ([f8a0dcc](https://github.com/karthikeyan-karuppiah/home-lab/commit/f8a0dcc1e70f4a9e2db6d412baa756b2bf43dbbb))
* **observability:** migrate Grafana password to file secret ([853c388](https://github.com/karthikeyan-karuppiah/home-lab/commit/853c388230f9808293badaa0385ab8a4e4e1b8f5))
* **observability:** mount TerraMaster DockerData containers path in Alloy ([803ce35](https://github.com/karthikeyan-karuppiah/home-lab/commit/803ce355b8385d5be20279c6fb708d7a55cac560))
* **observability:** use native Grafana /run.sh entrypoint and document compose-lint rules ([0356736](https://github.com/karthikeyan-karuppiah/home-lab/commit/03567367a786eebc1100387c2d754297cf56d047))
* **security:** allow container /logs streaming for Alloy in socket-proxy ([4ea3f50](https://github.com/karthikeyan-karuppiah/home-lab/commit/4ea3f506951772a92d5da6f799a94d0625c1d104))
* **security:** allow Docker SDK /_ping and /networks discovery in socket-proxy ([bc961bf](https://github.com/karthikeyan-karuppiah/home-lab/commit/bc961bf85749a8763baab17eea86ed04311d24b5))
* **security:** replace invalid -port flag with -proxyport in socket-proxy ([d374be5](https://github.com/karthikeyan-karuppiah/home-lab/commit/d374be5cff3da57d893711ef5a6ea44e7056fa5a))


### Documentation

* auto-sync service catalog and matrices [skip ci] ([dfb264d](https://github.com/karthikeyan-karuppiah/home-lab/commit/dfb264dd8bd2717318694fd1d1616ba0260de46d))
* auto-sync service catalog and matrices [skip ci] ([b2cc33c](https://github.com/karthikeyan-karuppiah/home-lab/commit/b2cc33cdff732b15197072a2227d7566c49e914d))
* auto-sync service catalog and matrices [skip ci] ([5d0d15b](https://github.com/karthikeyan-karuppiah/home-lab/commit/5d0d15b253eeb8b86cef5f025c6a332fd956914b))
* auto-sync service catalog and matrices [skip ci] ([6da82a7](https://github.com/karthikeyan-karuppiah/home-lab/commit/6da82a728cffea26dcaee2967aefaae321dfce71))
* auto-sync service catalog and matrices [skip ci] ([5c6ffe6](https://github.com/karthikeyan-karuppiah/home-lab/commit/5c6ffe69ea9d0d5086eea909801fda3dc54359ac))
* auto-sync service catalog and matrices [skip ci] ([3b96af6](https://github.com/karthikeyan-karuppiah/home-lab/commit/3b96af6be583d9fcf1875f5bf90e18a9a084f5ba))
* auto-sync service catalog and matrices [skip ci] ([548760d](https://github.com/karthikeyan-karuppiah/home-lab/commit/548760d1c32d3adbc28f922c8af9debe2267f6ea))
* auto-sync service catalog and matrices [skip ci] ([31538b7](https://github.com/karthikeyan-karuppiah/home-lab/commit/31538b7cf7c6eb14beb61bc773286a52220c7042))
* auto-sync service catalog and matrices [skip ci] ([a5aa367](https://github.com/karthikeyan-karuppiah/home-lab/commit/a5aa367234d24013446c26a37472969ba90ae260))
* **ci:** update network and flow diagram with the proxy ([c22f615](https://github.com/karthikeyan-karuppiah/home-lab/commit/c22f615af2bdf4cece1dc731d05504d5ad83a9ca))
* **readme:** clarify pull-based observability flows in architecture diagram ([1b75608](https://github.com/karthikeyan-karuppiah/home-lab/commit/1b75608dd7f09bb1d902337ccd337c423bd03dc6))
* **security:** add Mermaid sequence diagram to docs/socket-proxy.md ([78c1fe5](https://github.com/karthikeyan-karuppiah/home-lab/commit/78c1fe5f3cda0ee90a683129a5bc37033e6665cd))


### Code Refactoring

* **observability:** tail container logs via file discovery over socket-proxy ([e093969](https://github.com/karthikeyan-karuppiah/home-lab/commit/e0939696688a02f4afbd1c27c7044d016b1e8a1c))

## [1.8.1](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.8.0...v1.8.1) (2026-12-07)


### Bug Fixes

* **wireguard:** remove leftover env_file block triggering CL-0020 ([7c57dbd](https://github.com/karthikeyan-karuppiah/home-lab/commit/7c57dbd8e64c280b7705c18299e638de390a4ef9))


### Miscellaneous Chores

* **deps:** pin ghcr.io/wg-easy/wg-easy docker tag to 071f79a ([a8a6069](https://github.com/karthikeyan-karuppiah/home-lab/commit/a8a60695324e3827f18b40755f1f4f91e9fd0313))

## [1.8.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.7.3...v1.8.0) (2026-12-06)


### Features

* **wireguard:** upgrade wg-easy to v15 and remove SOPS env file ([ce51e79](https://github.com/karthikeyan-karuppiah/home-lab/commit/ce51e791a3eba7c7c53c12eaadf81d03529adff8)), closes [#38](https://github.com/karthikeyan-karuppiah/home-lab/issues/38)
* **wireguard:** upgrade wg-easy to v15 with secrets and declarative init ([c0b384f](https://github.com/karthikeyan-karuppiah/home-lab/commit/c0b384fb99be9fad679b5f17b00299b8e50220cc))
* **wireguard:** upgrade wg-easy to v15 with secrets and declarative init ([e24f98c](https://github.com/karthikeyan-karuppiah/home-lab/commit/e24f98cf408a8ab0c2e23282b75368e06328f4f7)), closes [#38](https://github.com/karthikeyan-karuppiah/home-lab/issues/38)


### Bug Fixes

* **wireguard:** align service secret reference to wg_env ([b2666d8](https://github.com/karthikeyan-karuppiah/home-lab/commit/b2666d83be586ed97e8a8e8a2c6cd7cbe881dd2e))
* **wireguard:** env_files added back for doc-cd to deploy docker-compose.enc.env ([4f837b1](https://github.com/karthikeyan-karuppiah/home-lab/commit/4f837b18c2c3350684d5ba6c0a2cd20a4370be0e))
* **wireguard:** mount SOPS file directly as Docker secret for doco-cd v0.88 ([6843309](https://github.com/karthikeyan-karuppiah/home-lab/commit/6843309d650a6bb279727556afa1dd31db93a93d))
* **wireguard:** remove obsolete iptables-backend from v15 entrypoint ([2628c58](https://github.com/karthikeyan-karuppiah/home-lab/commit/2628c581cb6bdf18ba01795a34c5b1b952979d69))
* **wireguard:** set INIT_DNS to NAS host IP 192.168.1.110 for Blocky DNS ([fde60da](https://github.com/karthikeyan-karuppiah/home-lab/commit/fde60dafa23932dc5e3fb99673d3df4bffed0911))


### Documentation

* auto-sync service catalog and matrices [skip ci] ([f7b76aa](https://github.com/karthikeyan-karuppiah/home-lab/commit/f7b76aa015f15d2c3412f8211233d65b5a90aa74))


### Miscellaneous Chores

* **wireguard:** pin image digest and enforce read-only rootfs ([5ab243b](https://github.com/karthikeyan-karuppiah/home-lab/commit/5ab243bb0f7307c67bc5c124b08a9f0bb3eed322)), closes [#38](https://github.com/karthikeyan-karuppiah/home-lab/issues/38)

## [1.7.3](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.7.2...v1.7.3) (2026-12-02)


### Bug Fixes

* **nginx:** allow exec on /run tmpfs and add required capabilities ([e9b9f2c](https://github.com/karthikeyan-karuppiah/home-lab/commit/e9b9f2cedb168d62e5d993e02cf7045fb249713e))
* **nginx:** remove read_only rootfs and keep RAM tmpfs for cache ([c5ea5ab](https://github.com/karthikeyan-karuppiah/home-lab/commit/c5ea5abff6a4b382104df274728fe41614335502))


### Documentation

* auto-sync service catalog and matrices [skip ci] ([0d616b6](https://github.com/karthikeyan-karuppiah/home-lab/commit/0d616b6fd09935d5a3fae9d5e21ecd915d613fc4))
* auto-sync service catalog and matrices [skip ci] ([416b8fc](https://github.com/karthikeyan-karuppiah/home-lab/commit/416b8fc942668f8b46e601eb4094e5c69629e2b5))
* auto-sync service catalog and matrices [skip ci] ([917b99b](https://github.com/karthikeyan-karuppiah/home-lab/commit/917b99b4db9c484219801e5a5ed0a00b06bb3053))


### Miscellaneous Chores

* **security:** harden nginx-proxy-manager compose configuration ([8bd1628](https://github.com/karthikeyan-karuppiah/home-lab/commit/8bd16289e0aab22badfff345e9053ae415e10cf5))

## [1.7.2](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.7.1...v1.7.2) (2026-12-02)


### Bug Fixes

* **ci:** use exclude_services mapping for CL-0005 in .compose-lint.yaml ([97cd7a1](https://github.com/karthikeyan-karuppiah/home-lab/commit/97cd7a1c501c13fa08229aff732f369927e00295))


### Documentation

* **ci:** strip sha256 image digests from service catalog and add comments ([1b4fb20](https://github.com/karthikeyan-karuppiah/home-lab/commit/1b4fb203dab7cd6d50c72a1f5b230b404e79a8ed))

## [1.7.1](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.7.0...v1.7.1) (2026-12-01)


### Bug Fixes

* **ci:** normalize array-style compose labels in docs sync workflow ([44140ec](https://github.com/karthikeyan-karuppiah/home-lab/commit/44140ec5af3a0f94e84a171f4bb0c09932141a98))
* **ci:** use -f TEXT for raw mermaid output in docker-compose-viz-mermaid ([4af1d4c](https://github.com/karthikeyan-karuppiah/home-lab/commit/4af1d4c3f4c4fe5d28497d03931fe25110ad5fff))
* **ci:** use valid docker-compose-viz-mermaid:1 image tag and remove duplicate command ([29fc7c3](https://github.com/karthikeyan-karuppiah/home-lab/commit/29fc7c325d7b650aabc369eeb0bd84c66b523b19))
* **ci:** wrap generated mermaid output in fenced code block ([c3010a2](https://github.com/karthikeyan-karuppiah/home-lab/commit/c3010a28e99d84a7f2462b4b9e1b54005ed69c4b))
* Correct the pin version for npm ([717f9bb](https://github.com/karthikeyan-karuppiah/home-lab/commit/717f9bbaa86706b5b9fd6dc901541db78ce7c5f4))
* **deps:** pin core container images to SHA256 digests ([6a9e539](https://github.com/karthikeyan-karuppiah/home-lab/commit/6a9e53950bfaf44a287169b89da2ba347963bd07))
* **docs:** resolve compose path expansion, mermaid fencing, and service labels ([512612a](https://github.com/karthikeyan-karuppiah/home-lab/commit/512612a317cc9ed6bd6b2b3ca40eb18d448438cd))
* **docs:** resolve compose path expansion, mermaid fencing, and service labels ([7a19425](https://github.com/karthikeyan-karuppiah/home-lab/commit/7a194257ded81c32b3b66bbb9d5a839b02ce04aa))
* the actions lock ([f5ef8a2](https://github.com/karthikeyan-karuppiah/home-lab/commit/f5ef8a27c50b021466350c16ed109d6cd00cb30e))


### Documentation

* add service catalog metadata labels to blocky compose config ([9abb445](https://github.com/karthikeyan-karuppiah/home-lab/commit/9abb44588305f21b561bade199198048a1682730))
* auto-sync service catalog and matrices [skip ci] ([e0e3f8e](https://github.com/karthikeyan-karuppiah/home-lab/commit/e0e3f8e03d61ed082b1097d95508d0e579d7095a))
* auto-sync service catalog and matrices [skip ci] ([7a6a4da](https://github.com/karthikeyan-karuppiah/home-lab/commit/7a6a4dad57141514319efa4d3157ff351b539f2d))
* auto-sync service catalog and matrices [skip ci] ([327a57e](https://github.com/karthikeyan-karuppiah/home-lab/commit/327a57ea3c06d2bc311f68d539ae87afae68d6b1))
* auto-sync service catalog and matrices [skip ci] ([e22f40a](https://github.com/karthikeyan-karuppiah/home-lab/commit/e22f40ae4ae7df86e9ccd890e68fde73988fc725))
* auto-sync service catalog and matrices [skip ci] ([5b1867f](https://github.com/karthikeyan-karuppiah/home-lab/commit/5b1867fbcd08633db8997452b1245b3054841f88))
* auto-sync service catalog and matrices [skip ci] ([a6c0195](https://github.com/karthikeyan-karuppiah/home-lab/commit/a6c0195967d713f1fb6b535a446fbc84735dac74))
* auto-sync service catalog, matrices, and diagrams [skip ci] ([83ba323](https://github.com/karthikeyan-karuppiah/home-lab/commit/83ba323bf7e65b1d3f08fc7b0e717524b724b17b))
* auto-sync service catalog, matrices, and diagrams [skip ci] ([2071961](https://github.com/karthikeyan-karuppiah/home-lab/commit/2071961ca3144f4e6a505ee4c0413f9a1a372371))
* auto-sync service catalog, matrices, and diagrams [skip ci] ([a337ae7](https://github.com/karthikeyan-karuppiah/home-lab/commit/a337ae71bad9023367185395d83e92f750021a32))
* auto-sync service catalog, matrices, and diagrams [skip ci] ([a179671](https://github.com/karthikeyan-karuppiah/home-lab/commit/a17967108ccbe59772b5ad67e68758bcfcf5482c))
* **ci:** include section headings, context, and collapsible wrappers in doc sync ([8926931](https://github.com/karthikeyan-karuppiah/home-lab/commit/8926931484e79cd24242350f91c65e6b1899b890))
* **docker:** add port topology metadata labels and 5-column port matrix generator ([7d3e5ef](https://github.com/karthikeyan-karuppiah/home-lab/commit/7d3e5ef65d49b79df41baa717b81fc5b7cb204b4))
* test automated compose documentation sync ([ed6af38](https://github.com/karthikeyan-karuppiah/home-lab/commit/ed6af38a447251b1e92b12720c94ebe35d80fb68))


### Miscellaneous Chores

* **deps:** pin dependencies ([c6b400b](https://github.com/karthikeyan-karuppiah/home-lab/commit/c6b400b6703ca9db0200714921ed110e054559c4))
* **deps:** pin dependencies ([4cd59cc](https://github.com/karthikeyan-karuppiah/home-lab/commit/4cd59cca33ed7296f573006f950b93d4d17a491a))

## [1.7.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.6.0...v1.7.0) (2026-11-30)


### Features

* **security:** authelia enforce read-only rootfs, drop capabilities, and add resource limits ([0710b49](https://github.com/karthikeyan-karuppiah/home-lab/commit/0710b49e43ec581e8419be5fe0a0d54347aed834))


### Bug Fixes

* **authelia:** add SETUID and SETGID capabilities for entrypoint privilege drop ([ef5080e](https://github.com/karthikeyan-karuppiah/home-lab/commit/ef5080ed1249f62792418bc7a84fe6c29f8e40ee))
* **authelia:** add writable tmpfs mounts for /var/tmp, /var/log, and /root ([b503a38](https://github.com/karthikeyan-karuppiah/home-lab/commit/b503a38beca44350e52a7ff0a4c5a3e95acbd483))
* **authelia:** invoke /app/authelia binary directly to bypass entrypoint su-exec and chown ([e3bbd43](https://github.com/karthikeyan-karuppiah/home-lab/commit/e3bbd432bd040a2b94c213d83343c88a0f7817fe))
* **authelia:** mount /tmp/certs tmpfs directory and remove unused filter env var ([c7b7270](https://github.com/karthikeyan-karuppiah/home-lab/commit/c7b727067439a49bf19b3a6db6ce01d46f5e3e89))
* **authelia:** pass only configuration.yml to --config flag ([27e9474](https://github.com/karthikeyan-karuppiah/home-lab/commit/27e947413ee237a8e224404b01035c996179cfa4))
* **authelia:** remove invalid keep_stdout without file_path and match host UID 1000 ([cb4b0e3](https://github.com/karthikeyan-karuppiah/home-lab/commit/cb4b0e3f3183f0250e2441f94173b6d4a58fa780))
* **authelia:** restore auth and music subdomains with port 8443 in session cookies ([48b4370](https://github.com/karthikeyan-karuppiah/home-lab/commit/48b43702bf06c36bfa0761d3d91185e0987b61f6))
* **authelia:** set explicit user 0:0 to bypass entrypoint chown on read-only configs ([18a3e23](https://github.com/karthikeyan-karuppiah/home-lab/commit/18a3e23ff138efbd04b059c1167dce830eeb9016))
* **authelia:** use --config.experimental.filters=template for v4.39 compatibility ([2868786](https://github.com/karthikeyan-karuppiah/home-lab/commit/286878647a218b7482f42de98d0c69e3ff58c50f))
* **monitoring:** move alloy storage path to /tmp/alloy ([7c72dfd](https://github.com/karthikeyan-karuppiah/home-lab/commit/7c72dfd305e1136f2d56c721a4325b6b91b61134))
* **monitoring:** set uid=0,gid=0 on alloy /var/lib/alloy/data tmpfs mount ([9e982fc](https://github.com/karthikeyan-karuppiah/home-lab/commit/9e982fc21b01f6b077f6a36cb118f048e302de9a))
* **observability:** remove duplicate command key in alloy service definition ([9f29b33](https://github.com/karthikeyan-karuppiah/home-lab/commit/9f29b33f08f248251a835618e11d45a0643bcc73))


### Reverts

* **authelia:** restore working compose and config with no-new-privileges and resource limits ([c8cc53d](https://github.com/karthikeyan-karuppiah/home-lab/commit/c8cc53d9222c4345a3b7f4eb84c307a574ebef59))


### Miscellaneous Chores

* **authelia:** document configuration.yml and configure read-only cert path ([9beb5b7](https://github.com/karthikeyan-karuppiah/home-lab/commit/9beb5b7dcf20a119200a309ea98f289b25de2c3d))

## [1.6.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.5.0...v1.6.0) (2026-11-29)


### Features

* **security:** blocky remove host port mapping 4000:4000 ([0f87b32](https://github.com/karthikeyan-karuppiah/home-lab/commit/0f87b3249896ae55be891c7428abf379c33cb75a))
* **security:** blocky unpublish port 4000, bridge to proxy network, and bump to v0.37.0 ([a6e8c58](https://github.com/karthikeyan-karuppiah/home-lab/commit/a6e8c5898a0b9144bc29271b2d482bfaeaa5f9cf))
* **security:** monitoring unpublish ports 3000 and 9090 and bridge to proxy network ([dc97d6d](https://github.com/karthikeyan-karuppiah/home-lab/commit/dc97d6d0e15696409bb844ab113850e06a0d941f))


### Bug Fixes

* **blocky:** restore full DoH endpoint and denylist paths in config.yml ([bb99b60](https://github.com/karthikeyan-karuppiah/home-lab/commit/bb99b60f391ac6426cfb550081fb6e6dba81d499))

## [1.5.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.4.0...v1.5.0) (2026-11-29)


### Features

* **monitoring:** ingest NPM JSON trace_access.log into Loki via Alloy ([0b26c18](https://github.com/karthikeyan-karuppiah/home-lab/commit/0b26c18ad5a42fface2601b4c79df979d00c4d42))
* **navidrome:** enable Authelia SSO and restrict traffic to proxy network ([ff4d455](https://github.com/karthikeyan-karuppiah/home-lab/commit/ff4d455b6fb80f4a33e6a141bce46e5f98bc4f8f))
* **nginx:** mount custom http_top.conf for JSON access logs and request ID tracing ([ce2a237](https://github.com/karthikeyan-karuppiah/home-lab/commit/ce2a237bfded5a79b792e7742d8627b4f6da9e80))
* **nginx:** preserve client-supplied X-Request-ID via $trace_id map ([9239c21](https://github.com/karthikeyan-karuppiah/home-lab/commit/9239c21e3d91832ae270a443e6abb7f302c7633d))
* **security:** place admin UIs and internal apps behind Authelia 2FA ([300abf5](https://github.com/karthikeyan-karuppiah/home-lab/commit/300abf59bed4f224fb7efde5fd4970026889a018))
* **security:** place NPM UI (81) behind Authelia 2FA ([a19232a](https://github.com/karthikeyan-karuppiah/home-lab/commit/a19232abeeece52766fc2c6b362527c0178b1cdf))
* **security:** place NPM UI (81) behind Authelia 2FA ([85f22d0](https://github.com/karthikeyan-karuppiah/home-lab/commit/85f22d04ecf5d85ffdec8ae4086f21636201539a))
* **security:** place NPM UI (81) behind Authelia 2FA ([3506a9b](https://github.com/karthikeyan-karuppiah/home-lab/commit/3506a9b685919e43172df709039db5b12ca3c637))
* **security:** place WireGuard UI (51821) behind Authelia 2FA ([e9b2d92](https://github.com/karthikeyan-karuppiah/home-lab/commit/e9b2d92e35830a16682c277ff5a9a62804259290))


### Bug Fixes

* **monitoring:** drop container logs older than 12h in Alloy and Loki ([f3e10cd](https://github.com/karthikeyan-karuppiah/home-lab/commit/f3e10cd9cf054065aee9752e5535d6be036e8f79))
* **monitoring:** enable tail_from_end in Alloy log sources to prevent replay rejections ([8555759](https://github.com/karthikeyan-karuppiah/home-lab/commit/8555759e076d8c29c26bff23ad44e6cf62d26557))
* **monitoring:** remove unsupported tail_from_end from loki.source.docker ([66bee68](https://github.com/karthikeyan-karuppiah/home-lab/commit/66bee68407de450c05bc364fda4457e46f537456))
* **nginx:** stage http_top.conf in /tmp and copy via entrypoint before /init ([94dda69](https://github.com/karthikeyan-karuppiah/home-lab/commit/94dda69651d415cb6125b17c57e5f9f06cb41148))
* **nginx:** update npm_http_top config path to ./http_top.conf ([d0cab2e](https://github.com/karthikeyan-karuppiah/home-lab/commit/d0cab2e11bd95f6ab2edb031156be7f538f091bb))
* **nginx:** write JSON access logs to /proc/1/fd/1 instead of /dev/stdout ([c0683db](https://github.com/karthikeyan-karuppiah/home-lab/commit/c0683dbbc32e86a837ff045b6fbe6dac7e2dda82))
* **wg-easy:** correct loopback IP typo in healthcheck ([c936716](https://github.com/karthikeyan-karuppiah/home-lab/commit/c93671664f87db78459de0ad6736c4c71915a3ca))
* **wg-easy:** correct loopback IP typo in healthcheck ([fe5b244](https://github.com/karthikeyan-karuppiah/home-lab/commit/fe5b24413107f255657b01b323c684069f0c5bca))
* **wg-easy:** remove  healthcheck ([59c14ab](https://github.com/karthikeyan-karuppiah/home-lab/commit/59c14abfe647e1efe65fea4f8fa27a493c139f3d))
* **wg-easy:** update healthcheck to target IPv4 port 51821 ([8c535c5](https://github.com/karthikeyan-karuppiah/home-lab/commit/8c535c50ba977e9491c4b542ab8b89f85cce69d4))


### Reverts

* **security:** place NPM UI (81) behind Authelia 2FA ([8405da8](https://github.com/karthikeyan-karuppiah/home-lab/commit/8405da8fda468e85d59df9948a55b38602fc3925))
* **security:** Revert place admin UIs and internal apps behind Authelia 2FA ([bb87a25](https://github.com/karthikeyan-karuppiah/home-lab/commit/bb87a25ae1885b401688fc2db4dd9632729435cf))
* **security:** Revert place admin UIs and internal apps behind Authelia 2FA ([ce12389](https://github.com/karthikeyan-karuppiah/home-lab/commit/ce12389e318e25c0bedbac236cfebe38cb2be6ee))
* **security:** Revert place admin UIs and internal apps behind Authelia 2FA ([b367e35](https://github.com/karthikeyan-karuppiah/home-lab/commit/b367e3500b6958eb7cd55aeb121b4cae256a0ca1))


### Documentation

* **architecture:** align packet journey and telemetry flow with 192.168.1.110, SSO, and Loki tracing ([aad878d](https://github.com/karthikeyan-karuppiah/home-lab/commit/aad878d24c12c5dc9dcb8350b7a3bf6c6c1b375e))
* **dns:** add TNAS Blocky and WireGuard network architecture runbook ([855b108](https://github.com/karthikeyan-karuppiah/home-lab/commit/855b1081b3842eb6a17234241b9342c5803d3e88))
* **observability:** add runbook for X-Request-ID tracing and ephemeral Loki setup ([0a82b3f](https://github.com/karthikeyan-karuppiah/home-lab/commit/0a82b3ffa115bfeb0ddc72e70cd66f65f6fc7919))
* **runbooks:** add operational runbook for Authelia SSO, 2FA, and Redis session management ([472eefb](https://github.com/karthikeyan-karuppiah/home-lab/commit/472eefb00edd68dceb403f23b254b3a7157862fe))


### Miscellaneous Chores

* **authelia:** add redis healthcheck and isolate session network ([f56bc7b](https://github.com/karthikeyan-karuppiah/home-lab/commit/f56bc7b86c891163190b7952039e79620e26f20b))
* **authelia:** revert log level from debug back to info ([fb3d6ed](https://github.com/karthikeyan-karuppiah/home-lab/commit/fb3d6ed69e6159bbae169ab8d7ef609637983976))
* **navidrome:** replace deprecated reverse proxy auth env vars with ND_EXTAUTH_* ([3700802](https://github.com/karthikeyan-karuppiah/home-lab/commit/370080237e7599fa6240cb308882371cdbeeac89))

## [1.4.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.3.4...v1.4.0) (2026-11-25)


### Features

* **blocky:** add explicit bootstrapDns upstream resolvers ([e513d7d](https://github.com/karthikeyan-karuppiah/home-lab/commit/e513d7d50d63688990fd6550b0822877604e79f9))


### Bug Fixes

* **blocky:** restore full denylist and DoH upstream URLs ([2cb41c7](https://github.com/karthikeyan-karuppiah/home-lab/commit/2cb41c7a170fbe27c569d1833eec82eb6ff0d290))
* **blocky:** restore valid denylist URLs and Cloudflare DoH endpoint ([32109d5](https://github.com/karthikeyan-karuppiah/home-lab/commit/32109d58ccfc90338b4f14b4ba063e4d5288b501))
* **blocky:** use direct raw blocklist URLs and Cloudflare DoH endpoint ([14ef7fc](https://github.com/karthikeyan-karuppiah/home-lab/commit/14ef7fcff90cb13e2edabcd8598626f01fb10206))


### Code Refactoring

* **blocky:** harden DNS firewall runtime and enforce image digests ([c8730e9](https://github.com/karthikeyan-karuppiah/home-lab/commit/c8730e96b91d5bd0d5e3f5d02616c6f3f085cb86)), closes [#14](https://github.com/karthikeyan-karuppiah/home-lab/issues/14)

## [1.3.4](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.3.3...v1.3.4) (2026-11-25)


### Bug Fixes

* **doco-cd:** increase auto-discovery depth to 6 ([c0365bf](https://github.com/karthikeyan-karuppiah/home-lab/commit/c0365bf12ecde1560b4638fdc571e67255f62952))
* **lint:** add missing trailing newline in docker-compose.yml ([272ea0a](https://github.com/karthikeyan-karuppiah/home-lab/commit/272ea0a5979b2526d03e475003258e47e98ec74e))
* **navidrome:** fix volume permissions and compose v2 resource schema ([52e3018](https://github.com/karthikeyan-karuppiah/home-lab/commit/52e30188286548422506ebfd2fc58b25e52475e3))
* **navidrome:** remove broken sha256 image digest pin ([828c50d](https://github.com/karthikeyan-karuppiah/home-lab/commit/828c50d3fb25b7efa2d96a333d3049769887e491))
* **user:** bring back the user who owns 1000 ([9512ad4](https://github.com/karthikeyan-karuppiah/home-lab/commit/9512ad47dfccb1b0cd82acc8932ef7ff213b65af))
* **user:** bring back the user who owns 1000 ([4a1afed](https://github.com/karthikeyan-karuppiah/home-lab/commit/4a1afed547ffb42b05365cb901afeb85c4817307))
* **user:** bring back the user who owns the Volumewq ([9c1f501](https://github.com/karthikeyan-karuppiah/home-lab/commit/9c1f5011fab3243857ee18b6d07e474432b3b8be))


### Documentation

* **architecture:** add six-stage mermaid sequence diagram for packet journey ([9c33308](https://github.com/karthikeyan-karuppiah/home-lab/commit/9c3330889e8348bf8de4a205c24d70e0421fd38e))


### Miscellaneous Chores

* **deps:** update ghcr.io/kimdre/doco-cd docker tag to v0.134.0 ([5c7cf51](https://github.com/karthikeyan-karuppiah/home-lab/commit/5c7cf511116db907c41a10d73892c77041ac1176))
* **deps:** update renovate/renovate docker tag to v44.239.1 ([1f9a641](https://github.com/karthikeyan-karuppiah/home-lab/commit/1f9a641d6c2443ae306b5aa005af1967a02e4fb4))


### Code Refactoring

* **navidrome:** harden application runtime context and isolate ingress port ([a04c778](https://github.com/karthikeyan-karuppiah/home-lab/commit/a04c7784593a9cefc717811ed0d2d97d2add2bc6)), closes [#14](https://github.com/karthikeyan-karuppiah/home-lab/issues/14)

## [1.3.3](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.3.2...v1.3.3) (2026-11-23)


### Bug Fixes

* **navidrome:** replace placeholder username in docker volume paths ([23d0d44](https://github.com/karthikeyan-karuppiah/home-lab/commit/23d0d44c52e6568d73f96e9699d5388f1feaced2))

## [1.3.2](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.3.1...v1.3.2) (2026-11-23)


### Miscellaneous Chores

* **deps:** update ghcr.io/0xerr0r/blocky docker tag to v0.36.0 ([8fffcf4](https://github.com/karthikeyan-karuppiah/home-lab/commit/8fffcf4e25fe3907eb00b909fc942a6d39b41791))

## [1.3.1](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.3.0...v1.3.1) (2026-11-22)


### Bug Fixes

* **authelia:** align session cookie URLs with NPM standard HTTPS ([25488ba](https://github.com/karthikeyan-karuppiah/home-lab/commit/25488bad05ad9261236ec6cee33cbccb35e35c75))
* **authelia:** align session cookie URLs with root domain on standard HTTPS ([d67f3da](https://github.com/karthikeyan-karuppiah/home-lab/commit/d67f3da4043427e0fd9658569efc2266e53d5718))
* **authelia:** restore :8443 port in session cookie URLs to match NPM ([0091b33](https://github.com/karthikeyan-karuppiah/home-lab/commit/0091b3344d41bc4b462a58a3006f8dc0757da62f))
* **authelia:** set session cookie URLs to standard HTTPS subdomains ([2da0f48](https://github.com/karthikeyan-karuppiah/home-lab/commit/2da0f4848b68668272c58acab94de0efc44fddb9))

## [1.3.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.2.0...v1.3.0) (2026-11-22)


### Features

* **observability:** enable prometheus metrics scraping for blocky ([907bbb1](https://github.com/karthikeyan-karuppiah/home-lab/commit/907bbb159907aa7432cb56de3f6df50b5ae38719))


### Miscellaneous Chores

* **renovate:** configure tiered automerge and perimeter safety overrides ([11aaf2b](https://github.com/karthikeyan-karuppiah/home-lab/commit/11aaf2b3185cf20018fbf37c1d0a151a96854a5b))

## [1.2.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.1.4...v1.2.0) (2026-11-16)


### Features

* **blocky:** add custom DNS mappings for auth.home.lab and music.home.lab ([7685181](https://github.com/karthikeyan-karuppiah/home-lab/commit/7685181e8204a7a550a31eca30ca0da59322a579))
* **identity:** introduce Authelia as central identity provider ([83cf025](https://github.com/karthikeyan-karuppiah/home-lab/commit/83cf02587c66e63b782f5af73f6f00c95e0660d8))
* **identity:** introduce Authelia as central identity provider ([1890d8d](https://github.com/karthikeyan-karuppiah/home-lab/commit/1890d8d353d60c9539eeebe7c3d042f8ff735b04))
* **identity:** introduce Authelia as central identity provider ([bf89513](https://github.com/karthikeyan-karuppiah/home-lab/commit/bf895133854c30de022ab736e20c22cda71a626b))


### Bug Fixes

* **authelia:** add port 8443 to authelia_url and default_redirection_url ([1e27fe2](https://github.com/karthikeyan-karuppiah/home-lab/commit/1e27fe29ba6947c6d54011526ff43b8444b0a7d3))
* **authelia:** Authelia password hash escaping in secrets.enc.env and WebAuthn config warning ([7aa68e8](https://github.com/karthikeyan-karuppiah/home-lab/commit/7aa68e8df512ed9e98c5c67a5926846705033848))
* **authelia:** re-encrypt users_database.enc.yml with valid YAML formatting ([d7b96ce](https://github.com/karthikeyan-karuppiah/home-lab/commit/d7b96ce90519fdeacc69fdbfae706597c2c5b88a))
* **authelia:** re-encrypt users_database.enc.yml with valid YAML formatting ([5da2b79](https://github.com/karthikeyan-karuppiah/home-lab/commit/5da2b79d81b261503d3cc5c0e67b88d1b25f40bd))
* **authelia:** rename user password hash and JWT secret env variables ([d37bc1b](https://github.com/karthikeyan-karuppiah/home-lab/commit/d37bc1b7535ff68c4c11098d0e02d89660da0916))
* **authelia:** update cookie domain to home.lab and wire Redis and env secrets ([762d15d](https://github.com/karthikeyan-karuppiah/home-lab/commit/762d15d12bcc3b20d4f45a5afcc40a152b5131fd))
* **authelia:** update USER_PASSWORD_HASH format in secrets.enc.env ([83112dc](https://github.com/karthikeyan-karuppiah/home-lab/commit/83112dc6e089481e549756958ab927ec632c9167))
* **authelia:** update USER_PASSWORD_HASH format in secrets.enc.env ([b3768a1](https://github.com/karthikeyan-karuppiah/home-lab/commit/b3768a1e87a88e6e94afc33df19a9feccef5519e))
* **authelia:** update USER_PASSWORD_HASH format in secrets.enc.env ([7c8b034](https://github.com/karthikeyan-karuppiah/home-lab/commit/7c8b034754122cb70298a6cf2a62a7f1a8570d3b))
* **authelia:** update USER_PASSWORD_HASH format in secrets.enc.env ([e15b120](https://github.com/karthikeyan-karuppiah/home-lab/commit/e15b120a0344a5851317d42565fb33b7a2b7f02b))
* Mount Authelia config files from Git via Docker Compose configs for doco-cd ([a8da737](https://github.com/karthikeyan-karuppiah/home-lab/commit/a8da73749021980c5aca2d3b7a3614f4f818b23f))


### Miscellaneous Chores

* **authelia:** encrypt users_database with SOPS ([16e841a](https://github.com/karthikeyan-karuppiah/home-lab/commit/16e841aded4e6e328a07c39695e69d882e2cb586))
* **lint:** ignore encrypted SOPS files in yamllint ([8efcd93](https://github.com/karthikeyan-karuppiah/home-lab/commit/8efcd936e338ea61b873fca625751ce51d03f261))
* **lint:** ignore encrypted SOPS files in yamllint ([27c63e5](https://github.com/karthikeyan-karuppiah/home-lab/commit/27c63e5d525784e449cbecb2503742c01657af94))
* **security:** rotate encrypted DuckDNS configuration ([b2003eb](https://github.com/karthikeyan-karuppiah/home-lab/commit/b2003eb3bd3fc0b5ed5921334be869d4c829bb25))

## [1.1.4](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.1.3...v1.1.4) (2026-11-15)


### Documentation

* add MIT license ([a22d87e](https://github.com/karthikeyan-karuppiah/home-lab/commit/a22d87ef8d98c913276f1be51697cc01acf3713f))
* fix GitHub Actions (ci & release) status badges in README ([33dc5eb](https://github.com/karthikeyan-karuppiah/home-lab/commit/33dc5eba1d39e746e142ed95c3d67cdd81d14b8f))
* fix GitHub Actions status badges in README ([5c356c9](https://github.com/karthikeyan-karuppiah/home-lab/commit/5c356c971fb4227ff1de771b5806ce4959b3ca14))
* fix GitHub Actions status badges in README ([8e1ace3](https://github.com/karthikeyan-karuppiah/home-lab/commit/8e1ace3590e88760a490f76e83f96c3010c6d888))


### Miscellaneous Chores

* **deps:** enforce container digest pinning and release age cooldown in renovate ([222d0ed](https://github.com/karthikeyan-karuppiah/home-lab/commit/222d0ed2935594328067298bee6ea64463f24a7e))
* **security:** redact personal DuckDNS domain and NAS paths ([0ffe8e2](https://github.com/karthikeyan-karuppiah/home-lab/commit/0ffe8e2bcb271d8eb8623ddc68679d9dfed7aebc))

## [1.1.3](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.1.2...v1.1.3) (2026-10-31)


### Miscellaneous Chores

* **deps:** update ghcr.io/kimdre/doco-cd docker tag to v0.131.0 ([51035c3](https://github.com/karthikeyan-karuppiah/home-lab/commit/51035c3d8270b53138fa127875fec0c7764741bd))
* **deps:** update ghcr.io/kimdre/doco-cd docker tag to v0.131.0 ([20a655b](https://github.com/karthikeyan-karuppiah/home-lab/commit/20a655bd67acc6718f95fedff538e68c089a9e4a))

## [1.1.2](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.1.1...v1.1.2) (2026-10-30)


### Bug Fixes

* correct matchFileNames schema property error inside renovate config ([5a714f8](https://github.com/karthikeyan-karuppiah/home-lab/commit/5a714f8c6a76e08fe1c96b429dd3574de47deea6))

## [1.1.1](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.1.0...v1.1.1) (2026-10-29)


### Miscellaneous Chores

* implement native bash conventional commit message git hooks ([178a478](https://github.com/karthikeyan-karuppiah/home-lab/commit/178a4785a9a29afac3b2c8be79003e69b0b4c0e3))

## [1.1.0](https://github.com/karthikeyan-karuppiah/home-lab/compare/v1.0.0...v1.1.0) (2026-10-29)


### Features

* add automated malware blocklist filtering to dns stack ([38b9b71](https://github.com/karthikeyan-karuppiah/home-lab/commit/38b9b71cd6b5d2dead0508be1c91e0a24df8bd87))
* add automated release management pipeline ([3d804e6](https://github.com/karthikeyan-karuppiah/home-lab/commit/3d804e67c2f9dcf50438552680eebf24ae5eedd7))
* implement prometheus and grafana observability stack core ([86a1aae](https://github.com/karthikeyan-karuppiah/home-lab/commit/86a1aae4651d61b2879c7884edc12b4352af1b04))
* introduce nginx proxy manager service core ([71b52d7](https://github.com/karthikeyan-karuppiah/home-lab/commit/71b52d7ef42556da81015c78b41bea7031b6ade1))
* introduce nginx proxy manager service core ([c3bff2d](https://github.com/karthikeyan-karuppiah/home-lab/commit/c3bff2dd1ba0138841935b2396ec621534c3c144))
* introduce nginx proxy manager service core ([7c69105](https://github.com/karthikeyan-karuppiah/home-lab/commit/7c69105dae78dc7109c4746165dc3d137065ac2b))
* introduce nginx proxy manager service core ([2c42b9a](https://github.com/karthikeyan-karuppiah/home-lab/commit/2c42b9a169d4d0adbf08b9b4767580506e8eed9a))
* introduce nginx proxy manager service core ([c84927a](https://github.com/karthikeyan-karuppiah/home-lab/commit/c84927a84168d0dadf3825cbb44606cc8dcb4a24))
* introduce nginx proxy manager service core ([58e248e](https://github.com/karthikeyan-karuppiah/home-lab/commit/58e248e94efe171a260e0bddf582d293012f6e4b))
* introduce nginx proxy manager service core ([8de3cd6](https://github.com/karthikeyan-karuppiah/home-lab/commit/8de3cd69f735a258ee8a576f5fc8865d80f988ac))
* introduce nginx proxy manager service core ([0e160a1](https://github.com/karthikeyan-karuppiah/home-lab/commit/0e160a1627d70e15e31e9e4dc7abc679427042a4))


### Bug Fixes

* correct blocky upstream doh endpoints and ad blocklist source url ([6656e2f](https://github.com/karthikeyan-karuppiah/home-lab/commit/6656e2fb677aeb57e2bfa44adbbddb30296c022a))
* enforce user root directive on prometheus container to remediate active query log permission denial ([89e685f](https://github.com/karthikeyan-karuppiah/home-lab/commit/89e685f6f8f7cd58402326216696be698b8d0813))
* enforce user root directive on prometheus container to remediate active query log permission denial ([8b80a47](https://github.com/karthikeyan-karuppiah/home-lab/commit/8b80a478047388c3040bb5a9ef22d77c3cf25660))
* implement zero-dependency native hadolint engine for dockerfiles ([7e78fa7](https://github.com/karthikeyan-karuppiah/home-lab/commit/7e78fa7aa588cad705af3a9a3c94d0ed5da3bc21))
* mispell ([a839052](https://github.com/karthikeyan-karuppiah/home-lab/commit/a8390524d62ba7fb9591610355662176b8c2a1d2))


### Documentation

* document automated CI/CD pipeline infrastructure in README ([63790d5](https://github.com/karthikeyan-karuppiah/home-lab/commit/63790d5eb2edf20fa689b5bcfa5c8747122163df))
* merge network flow mappings directly into ARCHITECTURE.md ([7a866bc](https://github.com/karthikeyan-karuppiah/home-lab/commit/7a866bc129748c91f9e7ac1ae9f60411903348dd))


### Miscellaneous Chores

* Configure Renovate ([00c9631](https://github.com/karthikeyan-karuppiah/home-lab/commit/00c9631281c5c358cc0701770bc3d9d91499e392))
* **deps:** update deluan/navidrome docker tag to v0.64.2 ([bd43f3e](https://github.com/karthikeyan-karuppiah/home-lab/commit/bd43f3eabbed047f04374aa4331f6eaea7f9262d))
* **deps:** update deluan/navidrome docker tag to v0.64.2 ([ae5b828](https://github.com/karthikeyan-karuppiah/home-lab/commit/ae5b82853809bc43fc861ee779caa1a913415559))
* **deps:** update ghcr.io/0xerr0r/blocky docker tag to v0.35.0 ([f9d72e7](https://github.com/karthikeyan-karuppiah/home-lab/commit/f9d72e7f33145fc84d01826423bf1e3ef3dad2f0))
* **deps:** update ghcr.io/0xerr0r/blocky docker tag to v0.35.0 ([5436af9](https://github.com/karthikeyan-karuppiah/home-lab/commit/5436af92412e97daac2f93e1e8e6df5b02916f14))
* **docs:** add renovate badge to readme header ([afc73d8](https://github.com/karthikeyan-karuppiah/home-lab/commit/afc73d8c02d1a43048871a7b546aaf9a3b3ebfab))
* fix yaml linting issues ([047f85c](https://github.com/karthikeyan-karuppiah/home-lab/commit/047f85ce17e7e0e51c8e0bae882f35a22e466bcc))
* fix yaml linting issues ([84b9fb7](https://github.com/karthikeyan-karuppiah/home-lab/commit/84b9fb77bb4345b120d7a8274a571ec6a4de3b84))
* fix yaml linting issues ([53f40e9](https://github.com/karthikeyan-karuppiah/home-lab/commit/53f40e90e42a5b5a49e943dd6813946fd111168e))
* fix yaml linting issues ([9aef1d7](https://github.com/karthikeyan-karuppiah/home-lab/commit/9aef1d7ddd1371cfc857d7486d8895b380550d24))
* force release please evaluation run ([c7c5219](https://github.com/karthikeyan-karuppiah/home-lab/commit/c7c52198db945aeb2d805d09d1120fb974f8084d))
* **infra:** add self-hosted renovate bot deployment ([49fd801](https://github.com/karthikeyan-karuppiah/home-lab/commit/49fd80117fd19af734a7d615fe4374928137b3bf))
* **infra:** add self-hosted renovate bot deployment ([4505c10](https://github.com/karthikeyan-karuppiah/home-lab/commit/4505c1004be21233b5edf27fb3eeb4518f66ece0))
* **infra:** add self-hosted renovate bot deployment ([b2b26b2](https://github.com/karthikeyan-karuppiah/home-lab/commit/b2b26b252d38591dc8e6a3a406b8dfeb59d35dd9))
* **infra:** add self-hosted renovate bot deployment ([88c236c](https://github.com/karthikeyan-karuppiah/home-lab/commit/88c236c33169ef0afa5a291b232e3b372927d7db))
* **infra:** add self-hosted renovate bot deployment ([8074df4](https://github.com/karthikeyan-karuppiah/home-lab/commit/8074df443fc6d4c298efdab5d0e868679c4948a3))
* **infra:** add self-hosted renovate bot deployment ([03ad371](https://github.com/karthikeyan-karuppiah/home-lab/commit/03ad371e0469e986e0378bde60d9423f98507fcd))
* **infra:** add self-hosted renovate bot deployment ([a280b04](https://github.com/karthikeyan-karuppiah/home-lab/commit/a280b04a7f61d2036a7bdd07e23cfd58a48a381f))
* **infra:** add self-hosted renovate bot deployment ([f556e21](https://github.com/karthikeyan-karuppiah/home-lab/commit/f556e21333ef20a90db25d221d06ff2d14907798))
* **infra:** add self-hosted renovate bot deployment ([b8f670c](https://github.com/karthikeyan-karuppiah/home-lab/commit/b8f670cbe5a89fbcccb92c5cadce065ffdba92ac))
* **infra:** add self-hosted renovate bot deployment ([a5787ec](https://github.com/karthikeyan-karuppiah/home-lab/commit/a5787ec4046d190034028ed3a3feba39499eabe7))
* **infra:** add self-hosted renovate bot deployment ([c35fd52](https://github.com/karthikeyan-karuppiah/home-lab/commit/c35fd52913054a8225ba05a25d1a2be6fb301b42))
* **infra:** add self-hosted renovate bot deployment ([bbe87ff](https://github.com/karthikeyan-karuppiah/home-lab/commit/bbe87fffe979335b8e49dbf7bf0583bf981cb9b6))
* **infra:** add self-hosted renovate bot deployment ([d74ddd8](https://github.com/karthikeyan-karuppiah/home-lab/commit/d74ddd8b5d49a59d35700575972f80afd43bc345))
* **infra:** add self-hosted renovate bot deployment ([a79e231](https://github.com/karthikeyan-karuppiah/home-lab/commit/a79e2315e8feda4ae8fb7f9910bc7a8bbf64e160))
* **infra:** add self-hosted renovate bot deployment ([74203be](https://github.com/karthikeyan-karuppiah/home-lab/commit/74203bef8fdc7bffd382a1287af8b23e7a89a052))
* **infra:** add self-hosted renovate bot deployment ([0311ced](https://github.com/karthikeyan-karuppiah/home-lab/commit/0311cedcc4ae5e523d82ef14ad0f65ca37efd09d))
* **infra:** add self-hosted renovate bot deployment ([f584b74](https://github.com/karthikeyan-karuppiah/home-lab/commit/f584b74a6a7a7ee43a73d87b012b39131300b524))
* **infra:** add self-hosted renovate bot deployment ([7963eef](https://github.com/karthikeyan-karuppiah/home-lab/commit/7963eef05e21c45b68ac08e9b8b46fe7301ba0de))
* **infra:** add self-hosted renovate bot deployment ([9f41460](https://github.com/karthikeyan-karuppiah/home-lab/commit/9f414607263f21baffc4f878196a7aeff776d3dc))
* **infra:** add self-hosted renovate bot deployment ([12b4184](https://github.com/karthikeyan-karuppiah/home-lab/commit/12b4184c3a806aa1c0bb7b0e95bea98b3edf021e))
* **infra:** add self-hosted renovate bot deployment ([704e38c](https://github.com/karthikeyan-karuppiah/home-lab/commit/704e38c5cd00be47e6002395341176af9880fcd4))
* **infra:** add self-hosted renovate bot deployment ([8621d61](https://github.com/karthikeyan-karuppiah/home-lab/commit/8621d617e2c37dfb327767842cbca46b4f6e3ca8))
* **infra:** add self-hosted renovate bot deployment ([db89ea4](https://github.com/karthikeyan-karuppiah/home-lab/commit/db89ea4cea9a602e89469ac44a467fe1962b6cb2))
* re-trigger release-please pipeline ([eafa7b9](https://github.com/karthikeyan-karuppiah/home-lab/commit/eafa7b99a8ae1c7e0bab5bf9ad960fbf5b2037f7))
* release please ([11e915c](https://github.com/karthikeyan-karuppiah/home-lab/commit/11e915c613daf230f44bb0b4d765f8a9a79553ab))
* **renovate:** configure conventional commits for release tracking ([b850923](https://github.com/karthikeyan-karuppiah/home-lab/commit/b850923520ca1c48aaa581cbea941518b38b4173))
* run hadolint if dockerfile exist ([2f49230](https://github.com/karthikeyan-karuppiah/home-lab/commit/2f49230e0b679a9203e4682e8bff7de2ae3333f1))
* update aqua security ([a887b47](https://github.com/karthikeyan-karuppiah/home-lab/commit/a887b478aa08db370e31826cd6ae89a4ff9a5790))
* update aqua security ([e49cca8](https://github.com/karthikeyan-karuppiah/home-lab/commit/e49cca85bca970964dbcbc1208c1eddf4f36fb6c))
* update blocky custom dns and switch wireguard to local blocky instance ([e8b83f7](https://github.com/karthikeyan-karuppiah/home-lab/commit/e8b83f7313145aaf7867474abf18ee73d15156fd))
* update blocky custom dns and switch wireguard to local blocky instance ([d465259](https://github.com/karthikeyan-karuppiah/home-lab/commit/d465259c687de826978c330fde1da43c792642d0))
* update blocky custom dns and switch wireguard to local blocky instance ([433b99a](https://github.com/karthikeyan-karuppiah/home-lab/commit/433b99ab3944fd59e7114dd92f4393a57a3ab009))
* update blocky custom dns and switch wireguard to local blocky instance ([82b3100](https://github.com/karthikeyan-karuppiah/home-lab/commit/82b3100098c505b0274df947112eb076046a7fd0))
* update blocky custom dns and switch wireguard to local blocky instance ([7c1be75](https://github.com/karthikeyan-karuppiah/home-lab/commit/7c1be75ade6a66f23f577cdb30d25a9fb342d9a5))
* update blocky custom dns and switch wireguard to local blocky instance ([a86f04b](https://github.com/karthikeyan-karuppiah/home-lab/commit/a86f04be56e05f002ee965c64715a7cca081966d))
* update blocky custom dns and switch wireguard to local blocky instance ([12f1aad](https://github.com/karthikeyan-karuppiah/home-lab/commit/12f1aad41dcf92b5b9d46fc8e81e183fef13900a))

## Changelog
