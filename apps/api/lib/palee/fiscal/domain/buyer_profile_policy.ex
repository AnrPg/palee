defmodule Palee.Fiscal.Domain.BuyerProfilePolicy do
  @moduledoc """
  The billing details of a buyer who asks for invoices (ADR-830): who they
  are, where they are and their tax number, checked against their country's
  rules (`TaxId`). Pure; the same rules check a buyer typed once at the desk
  and a profile kept for later.

  A buyer needs a name, a street, a postal code, a city, a country and a tax
  number: the ΑΦΜ (`tax_id`) in Greece, otherwise the tax number or the VAT
  number. What `FiscalDocumentPolicy` prints on an invoice is exactly
  `to_buyer/1` of the result.
  """

  alias Palee.Fiscal.Domain.{CountryProfile, TaxId}

  @text_fields ~w(name tax_office street building_number postal_code city email)a
  @required ~w(name street postal_code city)a
  @max_text 200

  @doc "Fields a caller may set."
  def fields, do: [:country_code, :tax_id, :vat_number] ++ @text_fields

  @doc """
  `{:ok, attrs}` with normalised values, or `{:error, {:invalid_fields,
  %{field => reason}}}`. A buyer's country defaults to the seller's.
  """
  def validate(changes, seller_country) when is_map(changes) do
    attrs =
      fields()
      |> Map.new(&{&1, value(changes, &1)})
      |> Map.new(fn
        {key, value} when key in @text_fields -> {key, clean(value)}
        other -> other
      end)
      |> Map.update!(:country_code, &(upcase(&1) || upcase(seller_country)))

    country = attrs.country_code

    errors =
      %{}
      |> check_country(country)
      |> check_required(attrs)
      |> check_lengths(attrs)
      |> check_email(attrs.email)

    {ids, errors} = check_ids(country, attrs, errors)

    if errors == %{},
      do: {:ok, Map.merge(attrs, ids)},
      else: {:error, {:invalid_fields, errors}}
  end

  def validate(_changes, _seller_country), do: {:error, :invalid_buyer}

  @doc "The buyer printed on an invoice (`FiscalDocumentPolicy` request shape)."
  def to_buyer(profile) do
    profile
    |> Map.take(
      [:name, :tax_id, :vat_number, :tax_office, :street, :building_number] ++
        [:postal_code, :city, :country_code, :email]
    )
    |> Map.reject(fn {_key, value} -> value in [nil, ""] end)
  end

  @doc "What a profile shows: its fields, nil when there is none."
  def public(nil), do: nil

  def public(profile),
    do: Map.take(profile, [:id, :updated_at] ++ fields())

  defp check_country(errors, country) do
    if CountryProfile.supported?(country) or valid_code?(country),
      do: errors,
      else: Map.put(errors, :country_code, :invalid)
  end

  defp valid_code?(country) when is_binary(country), do: Regex.match?(~r/^[A-Z]{2}$/, country)
  defp valid_code?(_country), do: false

  defp check_required(errors, attrs) do
    Enum.reduce(@required, errors, fn field, errors ->
      if is_nil(attrs[field]), do: Map.put(errors, field, :required), else: errors
    end)
  end

  defp check_lengths(errors, attrs) do
    Enum.reduce(@text_fields, errors, fn field, errors ->
      case attrs[field] do
        value when is_binary(value) ->
          if String.length(value) > @max_text, do: Map.put(errors, field, :too_long), else: errors

        _none ->
          errors
      end
    end)
  end

  defp check_email(errors, nil), do: errors

  defp check_email(errors, email) do
    if Regex.match?(~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, email),
      do: errors,
      else: Map.put(errors, :email, :invalid)
  end

  # An invoice names the buyer's tax number: the ΑΦΜ in Greece, the tax or
  # VAT number elsewhere.
  defp check_ids(country, attrs, errors) do
    {ids, errors} =
      Enum.reduce([:tax_id, :vat_number], {%{}, errors}, fn field, {ids, errors} ->
        case TaxId.normalize(attrs[field]) do
          nil ->
            {Map.put(ids, field, nil), errors}

          normalized ->
            if CountryProfile.supported?(country) do
              case TaxId.validate(country, field, normalized) do
                {:ok, valid} -> {Map.put(ids, field, valid), errors}
                {:error, reason} -> {ids, Map.put(errors, field, reason)}
              end
            else
              {Map.put(ids, field, normalized), errors}
            end
        end
      end)

    cond do
      Map.has_key?(errors, :tax_id) or Map.has_key?(errors, :vat_number) ->
        {ids, errors}

      is_nil(ids[:tax_id]) and is_nil(ids[:vat_number]) ->
        {ids, Map.put(errors, :tax_id, :required)}

      true ->
        {ids, errors}
    end
  end

  defp value(map, key), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))

  defp upcase(nil), do: nil
  defp upcase(value) when is_binary(value), do: value |> String.trim() |> String.upcase()
  defp upcase(_value), do: nil

  defp clean(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp clean(_value), do: nil
end
