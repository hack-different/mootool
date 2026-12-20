# frozen_string_literal: true

require 'spec_helper'

describe MooTool::Models::Decompressor do
  def payload(data, tag)
    fields = ['IM4P', tag, '1'].map { |s| OpenSSL::ASN1::IA5String.new(s) }
    der = OpenSSL::ASN1::Sequence.new(fields << OpenSSL::ASN1::OctetString.new(data))
    MooTool::Models::IMG4::IMG4Payload.new(der).payload
  end

  let(:cache) { [1, '0123456789abcdef', 1, 'x' * 20, 2, 1].pack('Va16Va20CC') }

  it 'reads version 1 cache entries for restore, system and cryptex tags' do
    %w[rtsc trst gtcd].each do |tag|
      expect(payload(cache, tag).to_h[:parsed]).to eq(
        version: 1, uuid: '30313233-3435-3637-3839-616263646566', count: 1,
        entries: [{ cdhash: '78' * 20, hash_type: 2, flags: 1 }]
      )
    end
  end

  it 'rejects truncated, overlong and unknown cache layouts without losing the payload' do
    [cache.chop, cache + 'x', cache[0, 8], [99].pack('V') + cache[4..]].each do |data|
      result = payload(data, 'trst')
      expect(result.value).to eq(data)
      expect(result.to_h[:parsed]).to have_key(:error)
    end
  end

  def entry(fields, data = '')
    'AA01' + [6 + fields.bytesize].pack('v') + fields + data
  end

  let(:directory) { entry("TYP1DPATP\0\0") }
  let(:file) { entry("TYP1FPATP\x03\0abcMOD2\xA4\x01DATA\x03\0".b, 'xyz') }
  let(:prefix) { 'pbze' + [4096].pack('Q>') }

  it 'walks multiple entries across compressed and stored blocks and preserves both byte streams' do
    raw = entry('TYP1FDATB' + [4060].pack('V'), 'x' * 4060) + directory
    expect(raw.bytesize).to eq(4096)
    compressed = LZFSE.lzfse_compress(raw)
    stream = prefix + [raw.size, compressed.size].pack('Q>2') + compressed + [file.size, file.size].pack('Q>2') + file
    result = payload(stream, 'msys')
    expect(result.data).to eq(stream)
    expect(result.value).to eq(raw + file)
    expect(result.to_h[:compression]).to eq(:pbze)
    entries = result.to_h[:parsed][:entries]
    expect(entries[1]).to eq('TYP' => 'D', 'PAT' => '')
    expect(entries.last).to include('PAT' => 'abc', 'MOD' => 0o644, 'DAT' => { offset: result.value.size - 3, length: 3 })
  end

  it 'recognizes raw archives without a hint' do
    expect(described_class.new(file).to_h[:parsed][:entries].first['PAT']).to eq('abc')
  end

  it 'reports malformed blocks, headers, field encodings and blobs' do
    [prefix, prefix + [2, 2].pack('Q>2') + 'a', 'AA01', entry('TYP1FUNK?'), file.chop].each do |data|
      expect(payload(data, 'msys').to_h[:parsed]).to have_key(:error)
    end
  end
end
