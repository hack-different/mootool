# frozen_string_literal: true

require 'stringio'
require 'lzfse'

module MooTool
  module Models
    # Read the subset of Apple Archive used in IPSW system mtree payloads.
    # All blob offsets refer to the uncompressed AA01 stream.
    class AppleArchive
      class ParseError < ArgumentError; end

      INTEGER_FORMATS = { '1' => 'C', '2' => 'v', '4' => 'V', '8' => 'Q<' }.freeze
      BLOB_FORMATS = { 'A' => 'v', 'B' => 'V', 'C' => 'Q<' }.freeze

      def initialize(data)
        @stream = StringIO.new(data)
      end

      # ParallelCompression stores blocks verbatim when compression saves no space.
      def decompress
        raise ParseError, 'expected pbze' unless read(4) == 'pbze'

        block_size = number('Q>')
        raise ParseError, 'invalid pbze header' if block_size.zero? || @stream.eof?

        output = +''.b
        until @stream.eof?
          size, stored = read(16).unpack('Q>2')
          raise ParseError, 'invalid pbze block size' unless size.between?(1, block_size) && stored.between?(1, size)

          block = read(stored)
          block = LZFSE.lzfse_decompress(block) if stored < size
          raise ParseError, 'pbze decoded length mismatch' unless block.bytesize == size

          output << block
        end
        output
      end

      def entries
        result = []
        result << entry until @stream.eof?
        result
      end

      private

      def read(length)
        raise ParseError, 'truncated Apple Archive' if length > @stream.size - @stream.pos

        @stream.read(length)
      end

      def number(format)
        read({ 'C' => 1, 'v' => 2, 'V' => 4, 'Q<' => 8, 'Q>' => 8 }.fetch(format)).unpack1(format)
      end

      def entry
        start = @stream.pos
        raise ParseError, 'expected AA01' unless read(4) == 'AA01'

        header_end = start + number('v')
        fields = {}
        blob_offset = header_end
        while @stream.pos < header_end
          key, type = read(4).unpack('a3a1')
          raise ParseError, 'invalid archive field key' unless key.match?(/\A[A-Z0-9]{3}\z/) && !fields.key?(key)

          if key == 'TYP'
            raise ParseError, 'invalid entry type' unless type == '1'

            fields[key] = read(1).force_encoding(Encoding::UTF_8)
            raise ParseError, 'invalid entry type' unless fields[key].ascii_only?
          elsif BLOB_FORMATS.key?(type)
            length = number(BLOB_FORMATS.fetch(type))
            fields[key] = { offset: blob_offset, length: length }
            blob_offset += length
          else
            fields[key] = field(type)
          end
        end
        raise ParseError, 'invalid AA01 header length' unless @stream.pos == header_end
        raise ParseError, 'truncated archive blob' if blob_offset > @stream.size

        @stream.pos = blob_offset
        raise ParseError, 'missing entry type' unless fields.key?('TYP')

        fields
      end

      def field(type)
        case type
        when 'P'
          path = read(number('v')).force_encoding(Encoding::UTF_8)
          raise ParseError, 'invalid archive path encoding' unless path.valid_encoding?

          path
        when 'T'
          seconds, nanoseconds = read(12).unpack('q<V')
          { seconds: seconds, nanoseconds: nanoseconds }
        else
          format = INTEGER_FORMATS[type]
          raise ParseError, "unsupported archive field type #{type.inspect}" unless format

          number(format)
        end
      end
    end
  end
end
