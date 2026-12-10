# RUBY_VERSION set by build.sh based on .ruby-version file
ARG RUBY_VERSION
FROM public.ecr.aws/docker/library/ruby:${RUBY_VERSION}-alpine

# DataDog logs source
LABEL com.datadoghq.ad.logs='[{"source": "ruby"}]'

# Create web application user to run as non-root
RUN addgroup -g 1000 webapp \
    && adduser -u 1000 -G webapp -s /bin/sh -D webapp \
    && mkdir -p /home/webapp/app
WORKDIR /home/webapp/app

# Upgrade alpine packages (useful for security fixes)
RUN apk upgrade --no-cache

# Install rails/app dependencies
RUN apk --no-cache add libc6-compat git postgresql-libs tzdata

# Copy dependency definitions and lock files
COPY Gemfile Gemfile.lock .ruby-version ./

# Install bundler version which created the lock file and configure it
RUN gem install bundler -v $(awk '/^BUNDLED WITH/ { getline; print $1; exit }' Gemfile.lock) \
    && bundle config --global gems.contribsys.com

# Install build-dependencies, then install gems, subsequently removing build-dependencies.
# Then drop what installed gems ship for their own development and this app doesn't use:
# the gem cache, git-gem .git folders, top-level spec/test/example folders, and every
# Gemfile.lock inside an installed gem or one of Ruby's bundled gems. Image scanners read
# those lock files as installed packages. The mkdir keeps find from failing when the app
# has no git-sourced gems.
RUN apk --no-cache add --virtual build-deps build-base postgresql-dev yaml-dev \
    && bundle install --jobs 20 --retry 2 \
    && apk del build-deps \
    && mkdir -p /usr/local/bundle/bundler/gems \
    && rm -rf /usr/local/bundle/cache /usr/local/bundle/bundler/gems/*/.git \
    && find /usr/local/bundle/gems /usr/local/bundle/bundler/gems -mindepth 2 -maxdepth 2 -type d \
         \( -name spec -o -name test -o -name tests -o -name example -o -name examples \) -exec rm -rf {} + \
    && find /usr/local/bundle/gems /usr/local/bundle/bundler/gems /usr/local/lib/ruby/gems \
         -type f -name Gemfile.lock -exec rm -f {} +

# Copy the application
COPY . .

# Environment required to build the application
ARG RAILS_ENV=production
ARG SESSION_REDIS_DB_INDEX=1
ARG SESSION_REDIS_HOST=localhost
ARG SESSION_REDIS_PORT=6379
ARG STORAGE_REDIS_DB_INDEX=1
ARG STORAGE_REDIS_HOST=localhost
ARG STORAGE_REDIS_PORT=6379
ARG SECRET_KEY_BASE=asdf
ARG SITE_URL=asdf
ARG SITE_HOST=asdf

# Compile assets
# Precompile bootsnap code in the same RUN as the chown; in an earlier layer
# the chown would store a second copy of the cache.
RUN bundle exec bootsnap precompile --gemfile app/ lib/ \
    && RAILS_ENV=$RAILS_ENV bundle exec rails assets:clobber assets:precompile \
    && chown -R webapp:webapp /home/webapp/

# Define volumes used by ECS to share public html and extra nginx config with nginx container
VOLUME /home/webapp/app/public
VOLUME /home/webapp/app/nginx-conf

# Run container process as non-root user
USER webapp

# Thruster listens on port 80 in front of Puma.
EXPOSE 80

# Silence Thruster's per-request slog JSON: it would double-log into the same
# stdout as the app's Ougai/Datadog stream (foreign schema, doubled volume).
ENV LOG_REQUESTS="false"

# Command to start rails behind Thruster (HTTP caching/compression + X-Sendfile).
CMD ["./bin/thrust", "bundle", "exec", "puma", "-C", "config/puma.rb"]

# Keep these last: VERSION changes on every build, so any layer after them rebuilds every time.
ARG VERSION="dev"
ENV DD_VERSION=${VERSION}

# Becomes Datadog's git.commit.sha container tag, which the security digest's promotion check reads.
ARG GIT_SHA=""
ENV DD_GIT_COMMIT_SHA=${GIT_SHA} \
    DD_GIT_REPOSITORY_URL=https://github.com/CruGlobal/familylife-gift-cards
