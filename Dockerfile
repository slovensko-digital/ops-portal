# syntax=docker/dockerfile:1
# check=error=true

# This Dockerfile is designed for production, not development. Use with Kamal or build'n'run by hand:
# docker build -t ops .
# docker run -d -p 80:80 -e RAILS_MASTER_KEY=<value from config/master.key> --name ops ops

# For a containerized dev environment, see Dev Containers: https://guides.rubyonrails.org/getting_started_with_devcontainer.html

# Make sure RUBY_VERSION matches the Ruby version in .ruby-version
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

# Rails app lives here
WORKDIR /rails

# Install base packages
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libvips postgresql-client libsqlite3-0 && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Set production environment
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development"

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libexif-dev libcurl4-openssl-dev pkg-config libyaml-dev libsqlite3-dev && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY Gemfile Gemfile.lock ./
# The bootsnap cache of gems and of the app go to their own directories outside /rails, so the
# final image keeps them in separate layers: a code change doesn't re-push the ~100 MB gem cache.
RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile --gemfile --cache-dir /bootsnap/gems

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times
RUN bundle exec bootsnap precompile --cache-dir /bootsnap/app app/ lib/

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY.
# Booting Rails here fills tmp/cache/bootsnap, which the image doesn't need.
RUN SECRET_KEY_BASE_DUMMY=1 APP_HOST=dummy ./bin/rails assets:precompile && \
    rm -rf tmp/cache/bootsnap




# Final stage for app image
FROM base

RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash

# Copy built artifacts, the ones that change least often first: gems, their bootsnap cache,
# the app's bootsnap cache, application
COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build --chown=rails:rails /bootsnap/gems/ /rails/tmp/cache/
COPY --from=build --chown=rails:rails /bootsnap/app/ /rails/tmp/cache/
COPY --from=build /rails /rails

# Run and own only the runtime files as a non-root user for security. tmp/cache isn't chowned
# recursively, that would copy the whole bootsnap cache into this layer again.
RUN chown rails:rails tmp tmp/cache && \
    chown -R rails:rails db log storage tmp/pids tmp/storage public/sitemaps
USER 1000:1000

# Entrypoint prepares the database.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Start server via Thruster by default, this can be overwritten at runtime
EXPOSE 80
CMD ["./bin/thrust", "./bin/rails", "server"]
