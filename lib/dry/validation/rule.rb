# frozen_string_literal: true

require "dry/validation/constants"

module Dry
  module Validation
    # Rules capture configuration and evaluator blocks
    #
    # When a rule is applied, it creates an `Evaluator` using schema result and its
    # block will be evaluated in the context of the evaluator.
    #
    # @see Contract#rule
    #
    # @api public
    class Rule < Function
      include ::Dry::Equalizer(:keys, :block, inspect: false)

      # @!attribute [r] keys
      #   @return [Array<Symbol, String, Hash>]
      #   @api private
      option :keys

      # @!attribute [r] macros
      #   @return [Array<Symbol>]
      #   @api private
      option :macros, default: proc { EMPTY_ARRAY.dup }

      # Evaluate the rule within the provided context
      #
      # @param [Contract] contract
      # @param [Result] result
      #
      # @api private
      def call(contract, result)
        Evaluator.new(
          contract,
          keys: keys,
          macros: macros,
          block_options: block_options,
          result: result,
          values: result.values,
          _context: result.context,
          &block
        )
      end

      # Define which macros should be executed
      #
      # @see Contract#rule
      # @return [Rule]
      #
      # @api public
      def validate(*macros, &block)
        @macros = parse_macros(*macros)
        @block = block if block
        self
      end

      # Define a validation function for each element of an array
      #
      # The function will be applied only if schema checks passed
      # for a given array item.
      # In a dot path, use `[]` to select a member of each item. The block
      # receives that member's value and the index of the containing item.
      # Missing members and members with schema errors are skipped. An array
      # member is passed as a whole. Only one array marker is supported.
      #
      # @example
      #   rule(:nums).each do |index:|
      #     key([:number, index]).failure("must be greater than 0") if value < 0
      #   end
      #   rule(:nums).each(min: 3)
      #   rule("contacts[].email").each do
      #     key.failure("invalid email") unless value.include?("@")
      #   end
      #   rule(address: :city) do
      #      key.failure("oops") if value != 'Munich'
      #   end
      #
      # @return [Rule]
      #
      # @api public
      #
      # rubocop:disable Metrics/AbcSize
      def each(*macros, &block)
        root, member = each_path(keys[0])
        macros = parse_macros(*macros)
        @keys = []

        @block = proc do
          items = values[root] if values.key?(root) && !result.base_error?(root)
          items&.each_with_index do |_, idx|
            path = [*root, idx, *member]

            next if result.schema_error?(path)
            next unless values.key?(path)

            evaluator = with(macros: macros, keys: [path], index: idx, &block)

            failures.concat(evaluator.failures)
          end
        end

        @block_options = map_keywords(block) if block

        self
      end
      # rubocop:enable Metrics/AbcSize

      # Return a nice string representation
      #
      # @return [String]
      #
      # @api public
      def inspect
        %(#<#{self.class} keys=#{keys.inspect}>)
      end

      # Parse function arguments into macros structure
      #
      # @return [Array]
      #
      # @api private
      def parse_macros(*args)
        args.each_with_object([]) do |spec, macros|
          case spec
          when Hash
            add_macro_from_hash(macros, spec)
          else
            macros << Array(spec)
          end
        end
      end

      def add_macro_from_hash(macros, spec)
        spec.each do |k, v|
          macros << [k, v.is_a?(::Array) ? v : [v]]
        end
      end

      private

      # Split once when defining the rule. Only the index varies between items.
      def each_path(key)
        unless key.is_a?(::String) && key.include?("[]")
          return [Schema::Path[key].to_a, EMPTY_ARRAY]
        end

        root, _, member = key.partition("[]")
        if member.include?("[]")
          raise InvalidKeysError, "Rule#each does not support multiple array markers in #{key.inspect}"
        end

        [Schema::Path[root].to_a, Schema::Path[member.delete_prefix(DOT)].to_a]
      end
    end
  end
end
