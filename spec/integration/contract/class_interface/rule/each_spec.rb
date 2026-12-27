# frozen_string_literal: true

require "dry/validation/contract"

RSpec.describe Dry::Validation::Contract, "Rule#each" do
  subject(:contract) { contract_class.new }

  context "using a block" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        params do
          required(:nums).array(:integer)
          optional(:small_integers).array(:integer)
          optional(:hash).hash do
            optional(:another_nums).array(:integer)
          end
        end

        rule(:nums).each do
          key.failure("invalid") if value < 3
        end

        rule(:small_integers).each do
          key.failure(:too_big) if value > 9
        end

        rule(hash: :another_nums).each do
          key.failure("invalid") if value < 3
        end

        rule(:nums).each do |context:|
          context[:sum] ||= 0
          context[:sum] += value
        end
      end
    end

    it "applies rule only when the value is an array" do
      expect(contract.(nums: "oops").errors.to_h).to eql(nums: ["must be an array"])
    end

    it "applies rule when an item passed schema checks" do
      expect(contract.(nums: ["oops", 1, 4, 0]).errors.to_h).to eql(
        nums: {0 => ["must be an integer"], 1 => ["invalid"], 3 => ["invalid"]}
      )
    end

    it "applies rule to nested values when an item passed schema checks" do
      expect(contract.(nums: [4], hash: {another_nums: ["oops", 1, 4]}).errors.to_h).to eql(
        hash: {another_nums: {0 => ["must be an integer"], 1 => ["invalid"]}}
      )
    end

    it "passes block options" do
      expect(contract.(nums: [10, 20]).context[:sum]).to eql(30)
    end

    it "returns error from the rule namespace without an index" do
      contract_class.config.messages.load_paths << SPEC_ROOT.join("fixtures/messages/errors.en.yml").realpath
      expect(contract.(small_integers: [11, 12], nums: [1]).errors.to_h).to eql(
        small_integers: {
          0 => ["is too big!"],
          1 => ["is too big!"]
        },
        nums: {0 => ["invalid"]}
      )
    end
  end

  context "with a member path inside an array" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        params do
          optional(:contacts).array(:hash) do
            required(:name).filled(:string)
            optional(:email).filled(:string)
            optional(:address).hash { required(:city).filled(:string) }
            optional(:phones).array(:hash) { required(:number).filled(:string) }
          end
        end

        rule("contacts[].email").each do |index:, context:|
          context[:emails] ||= []
          context[:emails] << [index, value]
          key.failure("invalid email") unless value.include?("@")
        end
      end
    end

    it "provides the member value and reports failures at the indexed key" do
      result = contract.(contacts: [{name: "Jane", email: "jane@example.org"}, {name: "John", email: "oops"}])

      expect(result.context[:emails]).to eql([[0, "jane@example.org"], [1, "oops"]])
      expect(result.errors.to_h).to eql(contacts: {1 => {email: ["invalid email"]}})
    end

    it "skips missing or invalid members but still checks siblings of invalid fields" do
      result = contract.(contacts: [12, {name: "Jo"}, {name: "Bo", email: ""}, {name: "", email: "bad"}])

      expect(result.context[:emails]).to eql([[3, "bad"]])
      expect(result.errors.to_h).to eql(
        contacts: {
          0 => ["must be a hash"],
          2 => {email: ["must be filled"]},
          3 => {name: ["must be filled"], email: ["invalid email"]}
        }
      )
    end

    it "supports macros on a nested member without traversing malformed parents" do
      contract_class.register_macro(:city) do |index:|
        key.failure("invalid city at #{index}") if value == "unknown"
      end
      contract_class.rule("contacts[].address.city").each(:city)

      result = contract.(contacts: [{name: "Jo", address: 42}, {name: "Bo", address: {city: "unknown"}}])
      expect(result.errors.to_h).to eql(
        contacts: {
          0 => {address: ["must be a hash"]},
          1 => {address: {city: ["invalid city at 1"]}}
        }
      )
    end

    it "does not run the block for absent, empty or invalid arrays" do
      expect(contract.({}).context[:emails]).to be_nil
      expect(contract.(contacts: []).context[:emails]).to be_nil
      expect(contract.(contacts: 1).errors.to_h).to eql(contacts: ["must be an array"])
    end

    it "passes a collection-valued member to the rule as a whole" do
      contract_class.rule("contacts[].phones").each do
        key.failure("too many") if value.size > 1
      end

      result = contract.(contacts: [{name: "Jo", phones: [{number: "1"}, {number: "2"}]}])
      expect(result.errors.to_h).to eql(contacts: {0 => {phones: ["too many"]}})
    end

    it "rejects ambiguous paths with multiple array markers" do
      expect {
        contract_class.rule("contacts[].phones[].number").each { key.failure("invalid") }
      }.to raise_error(Dry::Validation::InvalidKeysError, /multiple array markers/)
    end
  end

  context "using a simple macro" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        register_macro(:even?) do
          key.failure("invalid") unless value.even?
        end

        params do
          required(:nums).filled(:array)
          optional(:hash).hash do
            optional(:another_nums).filled(:array)
          end
        end

        rule(:nums).each(:even?)
        rule("hash.another_nums").each(:even?)
      end
    end

    it "applies rule when an item passed schema checks" do
      expect(contract.(nums: [2, 3]).errors.to_h).to eql(
        nums: {1 => ["invalid"]}
      )
    end

    it "applies rule to nested values when an item passed schema checks" do
      expect(contract.(nums: [4], hash: {another_nums: [2, 3]}).errors.to_h).to eql(
        hash: {another_nums: {1 => ["invalid"]}}
      )
    end
  end

  context "using multiple macros" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        register_macro(:even?) do
          key.failure("invalid") unless value.even?
        end

        register_macro(:below_ten?) do
          key.failure("too big") unless value < 10
        end

        params do
          required(:nums).filled(:array)
          optional(:hash).hash do
            required(:another_nums).filled(:array)
          end
        end

        rule(:nums).each(:even?, :below_ten?)
        rule(%i[hash another_nums]).each(:even?, :below_ten?)
      end
    end

    it "applies rules when an item passed schema checks" do
      expect(contract.(nums: [2, 15]).errors.to_h).to eql(
        nums: {1 => ["invalid", "too big"]}
      )
    end

    it "applies rules for nested values when an item passed schema checks" do
      expect(contract.(nums: [2], hash: {another_nums: [2, 15]}).errors.to_h).to eql(
        hash: {another_nums: {1 => ["invalid", "too big"]}}
      )
    end
  end

  context "using a macro with args" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        register_macro(:min) do |macro:|
          min = macro.args[0]
          key.failure("invalid") if value < min
        end

        params do
          required(:nums).array(:integer)
          optional(:hash).hash do
            optional(:another_nums).array(:integer)
          end
        end

        rule(:nums).each(min: 3)
        rule(hash: :another_nums).each(min: 3)
      end
    end

    it "applies rule when an item passed schema checks" do
      expect(contract.(nums: ["oops", 1, 4, 0]).errors.to_h).to eql(
        nums: {
          0 => ["must be an integer"], 1 => ["invalid"], 3 => ["invalid"]
        }
      )
    end

    it "applies rule to nested values when an item passed schema checks" do
      expect(contract.(nums: [4], hash: {another_nums: ["oops", 1, 4]}).errors.to_h).to eql(
        hash: {another_nums: {0 => ["must be an integer"], 1 => ["invalid"]}}
      )
    end
  end

  context "using a macro with multiple args" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        register_macro(:between) do |macro:|
          min, max = macro.args[0..1]
          key.failure("invalid") unless (min..max).cover?(value)
        end

        params do
          required(:nums).array(:integer)
          optional(:hash).hash do
            optional(:another_nums).array(:integer)
          end
        end

        rule(:nums).each(between: [3, 5])
        rule(hash: :another_nums).each(between: [3, 5])
      end
    end

    it "applies rule when an item passed schema checks" do
      expect(contract.(nums: ["oops", 4, 0, 6]).errors.to_h).to eql(
        nums: {0 => ["must be an integer"], 2 => ["invalid"], 3 => ["invalid"]}
      )
    end

    it "applies rule with nested values when an item passed schema checks" do
      expect(contract.(nums: [4], hash: {another_nums: ["oops", 4, 0]}).errors.to_h).to eql(
        hash: {another_nums: {0 => ["must be an integer"], 2 => ["invalid"]}}
      )
    end
  end

  context "using multiple macros with args" do
    let(:contract_class) do
      Class.new(Dry::Validation::Contract) do
        def self.name
          "TestContract"
        end

        register_macro(:min) do |macro:|
          min = macro.args[0]
          key.failure("invalid") if value < min
        end

        register_macro(:max) do |macro:|
          max = macro.args[0]
          key.failure("invalid") if value > max
        end

        params do
          required(:nums).array(:integer)
          optional(:hash).hash do
            optional(:another_nums).array(:integer)
          end
        end

        rule(:nums).each(min: 3, max: 5)
        rule(hash: :another_nums).each(min: 3, max: 5)
      end
    end

    it "applies rules when an item passed schema checks" do
      expect(contract.(nums: ["oops", 4, 0, 6]).errors.to_h).to eql(
        nums: {0 => ["must be an integer"], 2 => ["invalid"], 3 => ["invalid"]}
      )
    end

    it "applies rules for nested values when an item passed schema checks" do
      expect(contract.(nums: [4], hash: {another_nums: ["oops", 4, 0]}).errors.to_h).to eql(
        hash: {another_nums: {0 => ["must be an integer"], 2 => ["invalid"]}}
      )
    end
  end
end
