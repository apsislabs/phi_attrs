# frozen_string_literal: true

require "spec_helper"

RSpec.describe "phi_wrapping" do
  let(:missing_attribute_model) { build(:missing_attribute_model) }
  let(:missing_extend_model) { build(:missing_extend_model) }

  context "non existent attributes" do
    it "wrapping a method" do
      expect { missing_attribute_model }.not_to raise_error
    end

    it "extending a model" do
      expect { missing_extend_model }.to raise_error(NameError)
    end
  end

  context "when a migration adds a column after the model has loaded its schema" do
    let(:base) do
      stub_const("MigrationProbeBase", Class.new(ActiveRecord::Base))
      MigrationProbeBase.abstract_class = true
      MigrationProbeBase.establish_connection(adapter: "sqlite3", database: ":memory:")
      MigrationProbeBase
    end

    let(:model) do
      stub_const("MigrationProbe", Class.new(base) do
        self.table_name = "migration_probes"
        phi_model
      end)
      MigrationProbe
    end

    let(:record) do
      base.connection_pool.with_connection do |connection|
        connection.create_table(:migration_probes)
        id = model.create!.id

        connection.add_column(:migration_probes, :prev_denial_number, :string, default: "synthetic")

        expect(model.column_names).not_to include("prev_denial_number")
        model.find(id)
      end
    end

    after { base.remove_connection }

    it "guards and audits the new reader without defining a class accessor" do
      allow(PhiAttrs::Logger).to receive(:info).and_call_original

      expect { record.prev_denial_number }.to raise_error(PhiAttrs::Exceptions::PhiAccessException)

      values = record.get_phi("test-user", "testing migration overlap") do
        [record.prev_denial_number, record.prev_denial_number]
      end

      expect(values).to eq(["synthetic", "synthetic"])
      expect(PhiAttrs::Logger).to have_received(:info)
        .with(/Triggered by method: prev_denial_number/).once
      expect { record.prev_denial_number }.to raise_error(PhiAttrs::Exceptions::PhiAccessException)
      expect(model.method_defined?(:prev_denial_number)).to be(false)
    end

    it "honors explicit exclusions for the new reader" do
      model.exclude_from_phi :prev_denial_number
      allow(PhiAttrs::Logger).to receive(:info).and_call_original

      expect(record.prev_denial_number).to eq("synthetic")
      expect(PhiAttrs::Logger).not_to have_received(:info)
        .with(/Triggered by method: prev_denial_number/)
    end
  end

  context "FactoryBot create with validation on PHI attribute" do
    it "allows access during validation for new records" do
      expect { create(:patient_info) }.not_to raise_error
    end

    it "requires allow_phi for saved records" do
      patient = create(:patient_info)
      expect { patient.first_name }.to raise_error(PhiAttrs::Exceptions::PhiAccessException)
    end
  end
end
