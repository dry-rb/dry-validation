# frozen_string_literal: true

RSpec.describe Dry::Validation::Evaluator do
  subject(:contract) do
    contract_class.new
  end

  let(:contract_class) do
    Class.new(Dry::Validation::Contract) do
      schema do
        required(:email).filled(:string)
      end
    end
  end

  context "setting key failures using default rule path" do
    before do
      contract_class.rule(:email) do
        key.failure("is invalid")
      end
    end

    it "sets error under specified key" do
      expect(contract.(email: "foo").errors.to_h).to eql(email: ["is invalid"])
    end
  end

  context "when a rule reads the errors collected so far" do
    it "returns the error text even if a later rule already read the hash" do
      contract_class.rule(:email) { key.failure("is invalid") }
      contract_class.rule { result.errors.to_h }

      expect(contract.(email: "foo").errors.to_h).to eql(email: ["is invalid"])
    end

    it "renders failures added after the first read" do
      contract_class.rule(:email) { key.failure("is invalid") }
      contract_class.rule do
        result.errors.to_h
        base.failure("another failure")
      end

      errors = contract.(email: "foo").errors

      expect(errors.to_h).to eql(email: ["is invalid"], nil => ["another failure"])
      expect(errors.map(&:text)).to eql(["is invalid", "another failure"])
    end

    it "keeps each translated message with its metadata" do
      contract_class.config.messages.load_paths << SPEC_ROOT.join("fixtures/messages/errors.en.yml")

      contract_class.rule(:email) do
        key.failure(text: :invalid, code: 101)
        key.failure({text: :taken, code: 102}, email: value)
      end

      contract_class.rule do |context:|
        context[:earlier] = result.errors.to_h
      end

      result = contract.(email: "foo")
      messages = [
        {text: "oh noez bad email", code: 101},
        {text: "looks like foo is taken", code: 102}
      ]

      expect(result.context[:earlier]).to eql(email: messages)
      expect(result.errors.to_h).to eql(email: messages)
    end
  end

  context "setting key failures using via explicit path" do
    context "with a string message" do
      before do
        contract_class.rule(:email) do
          key(:contact).failure("is invalid")
        end
      end

      it "sets error under specified key" do
        expect(contract.(email: "foo").errors.to_h).to eql(contact: ["is invalid"])
      end
    end

    context "with a nested key as a hash and a string message" do
      before do
        contract_class.rule(:email) do
          key(contact: :details).failure("is invalid")
        end
      end

      it "sets error under specified key" do
        expect(contract.(email: "foo").errors.to_h).to eql(contact: {details: ["is invalid"]})
      end
    end

    context "with a symbol" do
      before do
        contract_class.config.messages.load_paths << SPEC_ROOT
          .join("fixtures/messages/errors.en.yml").realpath

        contract_class.rule(:email) do
          key(:contact).failure(:wrong)
        end
      end

      it "sets error under specified key" do
        expect(contract.(email: "foo").errors.to_h).to eql(contact: ["not right"])
      end
    end
  end

  context "setting base failures" do
    before do
      contract_class.rule(:email) do
        base.failure("is invalid")
      end
    end

    it "sets error under specified key" do
      expect(contract.(email: "foo").errors.to_h).to eql(nil => ["is invalid"])
    end
  end

  context "setting failures with meta data" do
    before do
      contract_class.rule(:email) do
        key.failure(text: "is invalid", code: 102)
      end
    end

    it "sets error under specified key" do
      errors = contract.(email: "foo").errors

      expect(errors.to_h).to eql(email: [text: "is invalid", code: 102])
      expect(errors.first.meta).to eql(code: 102)
    end

    context "without :text key" do
      before do
        contract_class.rule(:email) do
          key.failure(code: 102)
        end
      end

      it "raises argument error if no text key provided" do
        expect {
          contract.(email: "foo").errors
        }.to raise_error(ArgumentError, /Hash must contain :text key/)
      end
    end
  end

  context "when localized message id is invalid" do
    before do
      contract_class.rule(:email) do
        key.failure([:oops_bad_id])
      end
    end

    it "raises a meaningful error" do
      expect { contract.(email: "foo") }.to raise_error(ArgumentError, /oops_bad_id/)
    end
  end
end
