# ShrinkMyEvilPenguin: everyday commands. `make` lists them.
# Every target is a thin wrapper; the real commands are visible here.

.DEFAULT_GOAL := help
.PHONY: help ruby setup dev console scan health shrinks test test-system lint security check \
        image up down logs release nfs-server nfs-prod nfs-dev

IMAGE ?= ghcr.io/pulgamecanica/shrink-my-evil-penguin
# Media server (NFS server) and production worker, as reachable over ssh.
YOGA  ?= yoga
MINI  ?= mini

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

##@ NFS (SPEC §3; each step is safe to re-run)
nfs-server: ## On the media server: export /srv/data/media
	scp -q script/setup/nfs.sh $(YOGA):smep-nfs.sh
	ssh -t $(YOGA) 'sudo bash ~/smep-nfs.sh server'

nfs-prod: ## On the production worker: mount it read-write at /mnt/yoga-media
	scp -q script/setup/nfs.sh $(MINI):smep-nfs.sh
	ssh -t $(MINI) 'sudo bash ~/smep-nfs.sh prod'

nfs-dev: ## On this laptop: mount it over Tailscale and link /data
	sudo bash script/setup/nfs.sh dev
