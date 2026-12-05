.DEFAULT_GOAL := help
.PHONY: help ruby setup dev console scan health shrinks test test-system lint security check \
        image up down logs release nfs-server nfs-prod nfs-dev docs playground-wasm playground playground-publish

IMAGE ?= ghcr.io/pulgamecanica/shrink-my-evil-penguin
VAULT ?= yoga
FORGE ?= mini
ENV_FILE ?= .env

help: ## Show this list
	@awk 'BEGIN { FS = ":.*## " } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } \
	      /^[a-z-]+:.*## / { printf "  \033[36m%-13s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ Development
ruby: ## Install the Ruby from .ruby-version (rbenv + ruby-build)
	git -C "$$(rbenv root)/plugins/ruby-build" pull --ff-only
	rbenv install --skip-existing "$$(cat .ruby-version)"

setup: ## Install gems and prepare the databases
	bin/setup --skip-server

dev: ## Run web + Tailwind + worker. Restart it after adding a folder under app/ or a recurring task
	bin/dev

console: ## Rails console
	bin/rails console

scan: ## Rescan the library and re-match Radarr/Sonarr/qBittorrent/Seerr now
	bin/rails runner 'ScanLibraryJob.perform_now(force: true); puts "#{MediaFile.count} files; links: #{Setting[:match].inspect}"'

health: ## Run every health check now and print the results
	bin/rails runner 'RunHealthChecksJob.perform_now; Check.all.each { |c| r = HealthCheck.find_by(key: c.key); puts "#{r.status.ljust(8)} #{c.title.ljust(40)} #{r.message}" }'

shrinks: ## List shrinks with their stage and status
	bin/rails runner 'Shrink.includes(:media_file).order(:id).each { |s| puts "##{s.id.to_s.ljust(4)} #{s.status.ljust(16)} #{s.stage.ljust(10)} #{(s.progress * 100).round.to_s.rjust(3)}%  #{s.name}#{"  ! #{s.error}" if s.error}" }'

##@ Quality
test: ## Unit and integration tests (the pipeline tests need ffmpeg + rsync)
	bin/rails test

test-system: ## Browser tests in headless Chrome
	bin/rails test:system

lint: ## RuboCop
	bin/rubocop

security: ## Brakeman + bundler-audit + importmap audit
	bin/brakeman --no-pager -q
	bin/bundler-audit
	bin/importmap audit

check: test test-system lint security ## Everything CI runs

##@ Docker
image: ## Build the production image, tagged :dev
	docker build -t $(IMAGE):dev .

up: image ## Run web + worker locally from the dev image on :3999 (uses the real /mnt/yoga-media mount)
	SMEP_VERSION=dev SMEP_PORT=3999 docker compose -p smep-local up -d
	@echo "Open http://localhost:3999 (setup link: make logs)"

down: ## Stop the local stack (keeps its database volume)
	SMEP_VERSION=dev docker compose -p smep-local down

logs: ## Follow the local stack's logs
	SMEP_VERSION=dev docker compose -p smep-local logs -f

release: ## Tag and push vX.Y.Z; CI publishes the image (make release VERSION=0.1.0)
	@test -n "$(VERSION)" || { echo "Usage: make release VERSION=0.1.0"; exit 1; }
	@git diff --quiet && git diff --cached --quiet || { echo "Commit or stash your changes first."; exit 1; }
	git tag -a "v$(VERSION)" -m "v$(VERSION)"
	git push origin "v$(VERSION)"

##@ NFS
nfs-server: ## On the Vault (media server): export /srv/data/media
	scp -q script/setup/nfs.sh $(VAULT):smep-nfs.sh
	ssh -t $(VAULT) 'sudo bash ~/smep-nfs.sh server'

nfs-prod: ## On the Forge (worker host): mount it read-write at /mnt/yoga-media
	scp -q script/setup/nfs.sh $(FORGE):smep-nfs.sh
	ssh -t $(FORGE) 'sudo bash ~/smep-nfs.sh prod'

nfs-dev: ## On this laptop: mount it over Tailscale and link /data
	sudo bash script/setup/nfs.sh dev

##@ Docs

docs: ## Documentation, live, at http://localhost:8000
	docker run --rm -it -p 8000:8000 -v "$(CURDIR)":/docs squidfunk/mkdocs-material

##@ Playground
playground-wasm: ## Compile the app to pwa/public/app.wasm and the docs to pwa/public/docs, in Docker (slow the first time; reruns reuse build/)
	docker build -q -t smep-wasm-builder script/playground
	docker run --rm -v "$(CURDIR)":/app -v smep-wasm-bundle:/usr/local/bundle -w /app -e BUNDLE_WITHOUT= \
	  -e HOST_UID=$$(id -u):$$(id -g) smep-wasm-builder script/playground/build.sh
	docker run --rm -u $$(id -u):$$(id -g) -v "$(CURDIR)":/docs squidfunk/mkdocs-material build -q -d pwa/public/docs

playground: ## Docs + in-browser app at http://localhost:5173 (needs make playground-wasm once)
	cd pwa && bun install && bun run dev

playground-publish: playground-wasm ## Upload this commit's app.wasm + assets to Garage and point the docs site at them (keys in .env)
	@set -a; [ -f "$(ENV_FILE)" ] && . "$(abspath $(ENV_FILE))"; set +a; script/playground/publish.sh
