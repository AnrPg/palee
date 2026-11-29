defmodule Palee.Repo.Migrations.DocumentIssuanceAndBuyerProfiles do
  @moduledoc """
  ADR-830: which fiscal documents a box issues, and who asks for an invoice.

    * `fiscal_business_identities.document_issuance` – `receipts`,
      `invoices`, `receipts_and_invoices` or `none` (the box issues its
      documents elsewhere). NULL means the box has not chosen yet and Palee
      issues nothing; every box that already has an identity issued
      receipts until now and keeps doing so (`receipts`).
    * `fiscal_buyer_profiles` – the billing details (ΑΦΜ, name, address) a
      member or a corporate client gave the box, printed on their invoices.
      One per member and one per corporate client in a box.
    * the credit reason `invoice_requested`: the credit note of a receipt
      that was replaced by an invoice («Μετατροπή σε τιμολόγιο»).
  """

  use Ecto.Migration

  @issuance "'receipts', 'invoices', 'receipts_and_invoices', 'none'"

  def up do
    alter table(:fiscal_business_identities) do
      add :document_issuance, :string, size: 30
    end

    create constraint(:fiscal_business_identities, :fiscal_business_identities_issuance_check,
             check: "document_issuance IS NULL OR document_issuance IN (#{@issuance})"
           )

    execute("UPDATE fiscal_business_identities SET document_issuance = 'receipts'")

    drop constraint(:fiscal_documents, :fiscal_documents_credit_reason_check)

    create constraint(:fiscal_documents, :fiscal_documents_credit_reason_check,
             check: """
             credit_reason IS NULL OR (kind = 'credit_note' AND credit_reason IN
               ('product_return', 'billing_error', 'subscription_cancelled', 'other',
                'invoice_requested'))
             """
           )

    create table(:fiscal_buyer_profiles, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all)

      add :corporate_client_id,
          references(:finance_corporate_clients, type: :binary_id, on_delete: :delete_all)

      add :name, :string, size: 200, null: false
      add :tax_id, :string, size: 40
      add :vat_number, :string, size: 40
      add :tax_office, :string, size: 200
      add :street, :string, size: 200, null: false
      add :building_number, :string, size: 40
      add :postal_code, :string, size: 40, null: false
      add :city, :string, size: 200, null: false
      add :country_code, :string, size: 2, null: false
      add :email, :string, size: 200
      add :updated_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:fiscal_buyer_profiles, :fiscal_buyer_profiles_owner_check,
             check: "(user_id IS NULL) <> (corporate_client_id IS NULL)"
           )

    create constraint(:fiscal_buyer_profiles, :fiscal_buyer_profiles_tax_id_check,
             check: "tax_id IS NOT NULL OR vat_number IS NOT NULL"
           )

    create unique_index(:fiscal_buyer_profiles, [:organization_id, :user_id],
             where: "user_id IS NOT NULL",
             name: :fiscal_buyer_profiles_user_index
           )

    create unique_index(:fiscal_buyer_profiles, [:organization_id, :corporate_client_id],
             where: "corporate_client_id IS NOT NULL",
             name: :fiscal_buyer_profiles_corporate_client_index
           )

    execute("""
    CREATE TRIGGER fiscal_buyer_profiles_apply_tenant_context
    BEFORE INSERT OR UPDATE ON fiscal_buyer_profiles
    FOR EACH ROW EXECUTE FUNCTION palee_apply_tenant_context()
    """)

    execute("""
    CREATE POLICY fiscal_buyer_profiles_tenant_policy ON fiscal_buyer_profiles
    USING (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    WITH CHECK (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    """)

    execute("ALTER TABLE fiscal_buyer_profiles ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE fiscal_buyer_profiles FORCE ROW LEVEL SECURITY")
  end

  def down do
    drop table(:fiscal_buyer_profiles)

    drop constraint(:fiscal_documents, :fiscal_documents_credit_reason_check)

    create constraint(:fiscal_documents, :fiscal_documents_credit_reason_check,
             check: """
             credit_reason IS NULL OR (kind = 'credit_note' AND credit_reason IN
               ('product_return', 'billing_error', 'subscription_cancelled', 'other'))
             """
           )

    drop constraint(:fiscal_business_identities, :fiscal_business_identities_issuance_check)

    alter table(:fiscal_business_identities) do
      remove :document_issuance
    end
  end
end
