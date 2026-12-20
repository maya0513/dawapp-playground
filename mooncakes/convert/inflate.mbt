///|
/// DEFLATE (RFC 1951) decompression, written here because
/// the pure program parts of this system are implemented
/// in this repository. ZIP entries in compressed
/// MusicXML (.mxl) and DAWproject files carry raw
/// DEFLATE streams; this reads stored, fixed-Huffman and
/// dynamic-Huffman blocks, with back-references into the
/// output produced so far. The expected output size comes
/// from the ZIP central directory and bounds the work: a
/// stream that produces more, or ends at a different
/// size, is rejected instead of trusted.

///|
priv suberror InflateError {
  Invalid
}

///|
fn inflate_require(condition : Bool) -> Unit raise InflateError {
  if !condition {
    raise InflateError::Invalid
  }
}

///|
/// A bit reader over the compressed bytes. DEFLATE packs
/// bits from the least significant bit of each byte;
/// Huffman codes are then read most significant bit
/// first, one bit at a time.
priv struct BitReader {
  data : Array[Byte]
  pos : Array[Int32]
  bit : Array[Int32]
}

///|
fn read_bit(reader : BitReader) -> Int32 raise InflateError {
  inflate_require(reader.pos[0] < reader.data.length())
  let value = (reader.data[reader.pos[0]].to_int() >> reader.bit[0]) & 1
  reader.bit[0] = reader.bit[0] + 1
  if reader.bit[0] == 8 {
    reader.bit[0] = 0
    reader.pos[0] = reader.pos[0] + 1
  }
  value
}

///|
fn read_bits(reader : BitReader, count : Int32) -> Int32 raise InflateError {
  let mut value = 0
  for i in 0..<count {
    value = value | (read_bit(reader) << i)
  }
  value
}

///|
/// A canonical Huffman code as counts per code length
/// plus the symbols ordered by length and then by symbol,
/// which is all decoding needs.
priv struct Huffman {
  counts : Array[Int32]
  symbols : Array[Int32]
}

///|
fn huffman_of(lengths : Array[Int32]) -> Huffman raise InflateError {
  let counts : Array[Int32] = []
  for _ in 0..<16 {
    counts.push(0)
  }
  for length in lengths {
    counts[length] = counts[length] + 1
  }
  // An over-subscribed code assigns more codes of some
  // length than the space allows. An incomplete code is
  // left alone: the one-symbol distance code real
  // encoders write is incomplete, and a code that was
  // never assigned simply fails to decode.
  let mut left = 1
  for length in 1..<16 {
    left = (left << 1) - counts[length]
    inflate_require(left >= 0)
  }
  let symbols : Array[Int32] = []
  for length in 1..<16 {
    for symbol in 0..<lengths.length() {
      if lengths[symbol] == length {
        symbols.push(symbol)
      }
    }
  }
  { counts, symbols, }
}

///|
fn huffman_decode(
  reader : BitReader,
  huffman : Huffman,
) -> Int32 raise InflateError {
  let mut code = 0
  let mut first = 0
  let mut index = 0
  for length in 1..<16 {
    code = code | read_bit(reader)
    let count = huffman.counts[length]
    if code - first < count {
      return huffman.symbols[index + code - first]
    }
    index = index + count
    first = (first + count) << 1
    code = code << 1
  }
  raise InflateError::Invalid
}

///|
fn fixed_lengths() -> (Array[Int32], Array[Int32]) {
  let literal : Array[Int32] = []
  for symbol in 0..<288 {
    literal.push(
      if symbol < 144 {
        8
      } else if symbol < 256 {
        9
      } else if symbol < 280 {
        7
      } else {
        8
      },
    )
  }
  let distance : Array[Int32] = []
  for _ in 0..<30 {
    distance.push(5)
  }
  (literal, distance)
}

///|
fn dynamic_lengths(
  reader : BitReader,
) -> (Array[Int32], Array[Int32]) raise InflateError {
  let literal_count = read_bits(reader, 5) + 257
  let distance_count = read_bits(reader, 5) + 1
  let code_count = read_bits(reader, 4) + 4
  let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
  let code_lengths : Array[Int32] = []
  for _ in 0..<19 {
    code_lengths.push(0)
  }
  for i in 0..<code_count {
    code_lengths[order[i]] = read_bits(reader, 3)
  }
  let code_huffman = huffman_of(code_lengths)
  let total = literal_count + distance_count
  let lengths : Array[Int32] = []
  while lengths.length() < total {
    let symbol = huffman_decode(reader, code_huffman)
    if symbol < 16 {
      lengths.push(symbol)
    } else {
      let (repeat, previous) = if symbol == 16 {
        (
          read_bits(reader, 2) + 3,
          if lengths.length() > 0 {
            lengths[lengths.length() - 1]
          } else {
            0
          },
        )
      } else if symbol == 17 {
        (read_bits(reader, 3) + 3, 0)
      } else {
        (read_bits(reader, 7) + 11, 0)
      }
      inflate_require(lengths.length() + repeat <= total)
      for _ in 0..<repeat {
        lengths.push(previous)
      }
    }
  }
  let literal : Array[Int32] = []
  for i in 0..<literal_count {
    literal.push(lengths[i])
  }
  let distance : Array[Int32] = []
  for i in 0..<distance_count {
    distance.push(lengths[literal_count + i])
  }
  (literal, distance)
}

///|
fn inflate_block(
  reader : BitReader,
  out : Array[Byte],
  expected_size : Int32,
) -> Bool raise InflateError {
  let final_block = read_bits(reader, 1) == 1
  let block_type = read_bits(reader, 2)
  if block_type == 0 {
    // Stored: skip to a byte boundary, then a length and
    // its complement precede the literal bytes.
    if reader.bit[0] != 0 {
      reader.bit[0] = 0
      reader.pos[0] = reader.pos[0] + 1
    }
    inflate_require(reader.pos[0] + 4 <= reader.data.length())
    let length = reader.data[reader.pos[0]].to_int() |
      (reader.data[reader.pos[0] + 1].to_int() << 8)
    let complement = reader.data[reader.pos[0] + 2].to_int() |
      (reader.data[reader.pos[0] + 3].to_int() << 8)
    inflate_require(length == (complement ^ 0xFFFF))
    reader.pos[0] = reader.pos[0] + 4
    inflate_require(reader.pos[0] + length <= reader.data.length())
    for i in 0..<length {
      out.push(reader.data[reader.pos[0] + i])
    }
    reader.pos[0] = reader.pos[0] + length
    inflate_require(out.length() <= expected_size)
    return final_block
  }
  inflate_require(block_type == 1 || block_type == 2)
  let (literal_lengths, distance_lengths) = if block_type == 1 {
    fixed_lengths()
  } else {
    dynamic_lengths(reader)
  }
  let literal_huffman = huffman_of(literal_lengths)
  let distance_huffman = huffman_of(distance_lengths)
  let length_base = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
    83, 99, 115, 131, 163, 195, 227, 258,
  ]
  let length_extra = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5,
    5, 5, 0,
  ]
  let distance_base = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
    1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
  ]
  let distance_extra = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11,
    11, 12, 12, 13, 13,
  ]
  let mut done = false
  while !done {
    let symbol = huffman_decode(reader, literal_huffman)
    if symbol < 256 {
      out.push(symbol.to_byte())
    } else if symbol == 256 {
      done = true
    } else {
      inflate_require(symbol <= 285)
      let length_index = symbol - 257
      let length = length_base[length_index] +
        read_bits(reader, length_extra[length_index])
      let distance_symbol = huffman_decode(reader, distance_huffman)
      inflate_require(distance_symbol <= 29)
      let distance = distance_base[distance_symbol] +
        read_bits(reader, distance_extra[distance_symbol])
      inflate_require(distance <= out.length())
      for _ in 0..<length {
        out.push(out[out.length() - distance])
      }
    }
    inflate_require(out.length() <= expected_size)
  }
  final_block
}

///|
fn inflate_inner(
  data : Array[Byte],
  expected_size : Int32,
) -> Array[Byte] raise InflateError {
  let reader : BitReader = { data, pos: [0], bit: [0], }
  let out : Array[Byte] = []
  let mut final_block = false
  while !final_block {
    final_block = inflate_block(reader, out, expected_size)
  }
  inflate_require(out.length() == expected_size)
  out
}

///|
/// Decompress a raw DEFLATE stream to exactly
/// `expected_size` bytes, or None when the stream is not
/// a well-formed stream of that size.
fn inflate(data : Array[Byte], expected_size : Int32) -> Array[Byte]? {
  Some(inflate_inner(data, expected_size)) catch {
    _ => None
  }
}
