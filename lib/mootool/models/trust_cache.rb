# frozen_string_literal: true

module MooTool
  module Models
    # Version 1 trust cache inside a trst, rtsc or gtcd payload.
    class TrustCache
      class ParseError < ArgumentError; end

      HEADER_SIZE = 24
      ENTRY_SIZE = 22

      def self.parse(data)
        raise ParseError, 'truncated trust cache header' if data.bytesize < HEADER_SIZE

        version, uuid, count = data.unpack('Va16V')
        raise ParseError, "unsupported trust cache version #{version}" unless version == 1
        raise ParseError, 'trust cache length mismatch' unless data.bytesize == HEADER_SIZE + count * ENTRY_SIZE

        entries = Array.new(count) do |index|
          cdhash, hash_type, flags = data.unpack('H40CC', offset: HEADER_SIZE + index * ENTRY_SIZE)
          { cdhash: cdhash, hash_type: hash_type, flags: flags }
        end
        { version: version, uuid: UUIDTools::UUID.parse_raw(uuid).to_s, count: count, entries: entries }
      end
    end
  end
end
