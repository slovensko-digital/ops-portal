# The sections of the admin, listed in the top bar (layouts/_admin_nav) and as tiles on the admin home page.
module Admin::SectionsHelper
  AdminSection = Data.define(:name, :description, :icon, :path, :current)

  def admin_sections
    [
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
        path: admin_prompts_path,
        current: controller_path.start_with?("admin/prompt")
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
