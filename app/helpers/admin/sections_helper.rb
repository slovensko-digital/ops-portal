# The sections of the admin, listed in the top bar (layouts/_admin_nav) and as tiles on the admin home page.
module Admin::SectionsHelper
  AdminSection = Data.define(:name, :description, :icon, :path, :current)

  def admin_sections
    [
      AdminSection.new(
        name: "Obce",
        description: "Obce a ich mestské časti, či sú aktívne alebo archivované, a ich zodpovedné subjekty",
        icon: "landmark",
        path: admin_municipalities_path,
        current: controller_path.in?(%w[admin/municipalities admin/municipality_districts])
      ),
      AdminSection.new(
        name: "Zodpovedné subjekty",
        description: "Samosprávy a iné subjekty, či sú PRO alebo BASIC, aktívne alebo archivované",
        icon: "briefcase",
        path: admin_responsible_subjects_path,
        current: controller_path == "admin/responsible_subjects"
      ),
      AdminSection.new(
        name: "Hranice obcí",
        description: "Mapa hraníc obcí a mestských častí a ich spárovanie so samosprávami",
        icon: "map",
        path: admin_municipality_boundaries_path,
        current: controller_path == "admin/municipality_boundaries"
      ),
      AdminSection.new(
        name: "Používatelia",
        description: "Používatelia portálu, ich typ, stav a spôsob prihlásenia",
        icon: "users",
        path: admin_users_path,
        current: controller_path == "admin/users"
      ),
      AdminSection.new(
        name: "Testovanie promptov",
        description: "Úprava promptov pre Gemini, testovacie prípady a publikovanie verzií",
        icon: "flask-conical",
        path: admin_ai_prompts_path,
        current: controller_path.start_with?("admin/ai_prompt")
      ),
      AdminSection.new(
        name: "GoodJob",
        description: "Front jobov na pozadí, naplánované úlohy a chyby",
        icon: "list-todo",
        path: good_job.root_path,
        current: false
      )
    ]
  end
end
