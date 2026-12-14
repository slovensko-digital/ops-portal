require "test_helper"

class ProfilesControllerTest < ActionDispatch::IntegrationTest
  test "failed profile update does not persist preferred localities" do
    user = users(:one)
    post "/login", params: { email: user.email, password: "password" }
    assert_response :redirect

    nitra = municipalities(:Nitra)
    assert_not_includes user.reload.municipalities.pluck(:id), nitra.id

    patch profile_path, params: { user: { name: "", municipality_ids: [ "", nitra.id ] } }
    assert_response :unprocessable_entity

    assert_not_includes user.reload.municipalities.pluck(:id), nitra.id
  end

  test "profile update persists preferred municipalities and districts" do
    user = users(:one)
    post "/login", params: { email: user.email, password: "password" }
    assert_response :redirect

    nitra = municipalities(:Nitra)
    petrzalka = municipality_districts(:Petržalka)

    patch profile_path, params: { user: { municipality_ids: [ "", nitra.id ], municipality_district_ids: [ "", petrzalka.id ] } }
    assert_redirected_to edit_profile_path

    user.reload
    assert_equal [ nitra.id ], user.municipalities.pluck(:id)
    assert_equal [ petrzalka.id ], user.municipality_districts.pluck(:id)
  end

end
