require "uri"

# Local development only, for bin/ops, bin/worktree and bin/activate-seeded-municipalities: the environment of a
# portal checkout and the names of its databases, Docker compose projects and Backoffices. See "Work on several
# branches at once" in README.md.
#
# The clones (ops/ops-portal, ...) are the environment main, with the names from before environments: ops_development,
# ops_triage_development, the compose project ops-triage-zammad, the Backoffice malacky, ... A worktree made by
# bin/worktree is the environment of its folder, e.g. admin-home, OPS_ENV in its .env.development.local, and has the
# same names with the environment in them: ops_development_admin_home, ops_test_admin_home,
# ops_triage_development_admin_home, ops-triage-zammad-admin-home, the Backoffice malacky-admin-home (its project
# ops-backoffice-malacky-admin-home, database ops_backoffice_malacky_admin_home_development and .env.<instance>).
module LocalDev
  # the folder of the process listening on the port, e.g. bin/dev of an environment on 3000, nil when none or unknown
  def self.listening_dir(port)
    pid = IO.popen([ "lsof", "-nP", "-tiTCP:#{port}", "-sTCP:LISTEN" ], err: File::NULL, &:read).split.first
    dir = pid && IO.popen([ "lsof", "-a", "-p", pid, "-d", "cwd", "-Fn" ], err: File::NULL, &:read)[/^n(.+)$/, 1]
    dir && File.realpath(dir)
  rescue SystemCallError
    nil
  end

  class Environment
    MAIN = "main"
    # used in database names, host names and compose project names. At most 25: Postgres cuts names at 63, e.g.
    # ops_backoffice_malacky_<environment>_development
    NAME = /\A(?!main\z)[a-z0-9][a-z0-9-]{0,24}\z/

    # the files dotenv loads in development, the first one that has a value wins, see Dotenv::Rails
    DOTENV_FILES = %w[.env.development.local .env.local .env.development .env].freeze

    attr_reader :portal_dir, :name

    def self.valid_name?(name) = NAME.match?(name)

    def initialize(portal_dir, name: nil)
      @portal_dir = portal_dir
      @name = name || dotenv("OPS_ENV") || MAIN
    end

    def main? = name == MAIN

    # a linked worktree (.git is a file) without OPS_ENV would use the databases of main
    def check!
      return unless main? && File.file?(File.join(portal_dir, ".git"))

      abort "#{portal_dir} is a worktree without an environment of its own, it would use the databases of main. " \
        "Make worktrees with bin/worktree, see \"Work on several branches at once\" in README.md"
    end

    def portal_database = "ops_development#{suffix("_")}"
    def portal_test_database = "ops_test#{suffix("_")}"
    def triage_project = "ops-triage-zammad#{suffix("-")}"
    def triage_database = "ops_triage_development#{suffix("_")}"
    # e.g. malacky, malacky-admin-home: dev/up and dev/compose in ops-backoffice-saas take it as the instance
    def backoffice_instance(instance) = "#{instance}#{suffix("-")}"
    def backoffice_project(instance) = "ops-backoffice-#{backoffice_instance(instance)}"
    def backoffice_database(instance) = "ops_backoffice_#{backoffice_instance(instance).tr("-", "_")}_development"

    def database_url
      dotenv("DATABASE_URL") || abort("No DATABASE_URL in #{File.join(portal_dir, ".env")}")
    end

    # DATABASE_URL with another database, by default the maintenance database postgres
    def postgres_url(database = "postgres") = URI(database_url).tap { _1.path = "/#{database}" }.to_s

    # like dotenv: ENV first, then the files
    def dotenv(key)
      return ENV[key] unless ENV[key].to_s.empty?

      DOTENV_FILES.each do |file|
        path = File.join(portal_dir, file)
        value = File.exist?(path) && File.read(path)[/^#{key}=["']?([^\s"']+)/, 1]
        return value if value
      end
      nil
    end

    private

    def suffix(separator) = main? ? "" : "#{separator}#{name.tr("-", separator)}"
  end
end
