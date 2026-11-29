defmodule Palee.Fiscal.Domain.BuyerProfilePolicyTest do
  @moduledoc "ADR-830: billing details a member or a corporate client keeps."
  use ExUnit.Case, async: true

  alias Palee.Fiscal.Domain.BuyerProfilePolicy

  @valid %{
    "name" => "  Acme ΑΕ ",
    "tax_id" => "094 014 201",
    "tax_office" => "ΦΑΕ Αθηνών",
    "street" => "Ερμού",
    "building_number" => "10",
    "postal_code" => "10563",
    "city" => "Αθήνα"
  }

  test "normalises the details and takes the seller's country" do
    assert {:ok, attrs} = BuyerProfilePolicy.validate(@valid, "GR")
    assert attrs.name == "Acme ΑΕ"
    assert attrs.tax_id == "094014201"
    assert attrs.country_code == "GR"
    assert BuyerProfilePolicy.to_buyer(attrs) |> Map.has_key?(:tax_office)
  end

  test "names each missing or wrong field" do
    assert {:error, {:invalid_fields, errors}} =
             BuyerProfilePolicy.validate(%{@valid | "city" => " ", "tax_id" => "123456789"}, "GR")

    assert errors[:city] == :required
    assert Map.has_key?(errors, :tax_id)

    assert {:error, {:invalid_fields, %{email: :invalid}}} =
             BuyerProfilePolicy.validate(Map.put(@valid, "email", "nope"), "GR")
  end

  test "an invoice needs a tax number" do
    assert {:error, {:invalid_fields, errors}} =
             BuyerProfilePolicy.validate(Map.delete(@valid, "tax_id"), "GR")

    assert map_size(errors) > 0
  end

  test "public/1 shows nothing without a profile" do
    assert BuyerProfilePolicy.public(nil) == nil
  end
end
