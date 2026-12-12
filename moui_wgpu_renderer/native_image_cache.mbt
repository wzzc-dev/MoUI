///|
/// Default owner-local decoded-image budget for one native WGPU renderer
/// session. Decoded RGBA pixels and uploaded textures each get their own fixed
/// budget so neither cache can grow without bound during a long session.
let native_image_cache_budget_bytes_default : Int64 = 32L * 1024L * 1024L

///|
/// Per-entry accounting floor for map/key bookkeeping and the image binding
/// objects. Without it, many 1x1 images could grow one map entry per source
/// while staying under a pure pixel-byte budget.
let native_image_cache_entry_overhead_bytes : Int64 = 4L * 1024L

///|
/// Bound the negative image cache so unavailable sources do not accumulate one
/// entry per lookup for the lifetime of the renderer.
let native_failed_image_cache_capacity_default : Int32 = 256

///|
/// Estimated resident bytes for one RGBA8 image. Both the decoded pixel buffer
/// and its uploaded texture use four bytes per pixel.
fn native_image_entry_bytes(width : Int32, height : Int32) -> Int64 {
  let width = if width > 0 { width.to_int64() } else { 0L }
  let height = if height > 0 { height.to_int64() } else { 0L }
  width * height * 4L + native_image_cache_entry_overhead_bytes
}

///|
priv struct NativeImageCacheEntry[V] {
  value : V
  byte_size : Int64
  last_used : Int64
}

///|
/// Small deterministic LRU over renderer-owned image values. `store` returns
/// evicted values so callers can release GPU objects; a value larger than the
/// budget is retained alone instead of being evicted immediately and reloaded.
priv struct NativeImageCache[V] {
  entries : Map[String, NativeImageCacheEntry[V]]
  mut total_bytes : Int64
  max_bytes : Int64
  mut clock : Int64
}

///|
fn[V] NativeImageCache::new(
  max_bytes~ : Int64 = native_image_cache_budget_bytes_default,
) -> NativeImageCache[V] {
  {
    entries: Map([]),
    total_bytes: 0L,
    max_bytes: if max_bytes > 0L {
      max_bytes
    } else {
      0L
    },
    clock: 0L,
  }
}

///|
fn[V] NativeImageCache::length(self : NativeImageCache[V]) -> Int32 {
  self.entries.length()
}

///|
fn[V] NativeImageCache::byte_size(self : NativeImageCache[V]) -> Int64 {
  self.total_bytes
}

///|
fn[V] NativeImageCache::max_bytes(self : NativeImageCache[V]) -> Int64 {
  self.max_bytes
}

///|
fn[V] NativeImageCache::next_tick(self : NativeImageCache[V]) -> Int64 {
  self.clock = self.clock + 1L
  self.clock
}

///|
fn[V] NativeImageCache::oldest_key(self : NativeImageCache[V]) -> String? {
  let mut oldest : String? = None
  let mut oldest_tick = 0L
  for source, entry in self.entries {
    match oldest {
      None => {
        oldest = Some(source)
        oldest_tick = entry.last_used
      }
      Some(_) =>
        if entry.last_used < oldest_tick {
          oldest = Some(source)
          oldest_tick = entry.last_used
        }
    }
  }
  oldest
}

///|
fn[V] NativeImageCache::remove_without_release(
  self : NativeImageCache[V],
  source : String,
) -> V? {
  match self.entries.get(source) {
    None => None
    Some(entry) => {
      self.entries.remove(source)
      self.total_bytes -= entry.byte_size
      Some(entry.value)
    }
  }
}

///|
fn[V] NativeImageCache::get(self : NativeImageCache[V], source : String) -> V? {
  match self.entries.get(source) {
    None => None
    Some(entry) => {
      self.entries.set(source, { ..entry, last_used: self.next_tick(), })
      Some(entry.value)
    }
  }
}

///|
fn[V] NativeImageCache::store(
  self : NativeImageCache[V],
  source : String,
  value : V,
  byte_size : Int64,
) -> Array[V] {
  let byte_size = if byte_size > 0L { byte_size } else { 0L }
  let evicted : Array[V] = []
  match self.remove_without_release(source) {
    Some(old) => evicted.push(old)
    None => ()
  }
  if self.max_bytes() > 0L {
    while self.length() > 0 && self.byte_size() + byte_size > self.max_bytes() {
      match self.oldest_key() {
        None => break
        Some(oldest) =>
          match self.remove_without_release(oldest) {
            Some(old) => evicted.push(old)
            None => break
          }
      }
    }
  }
  self.entries.set(source, { value, byte_size, last_used: self.next_tick(), })
  self.total_bytes += byte_size
  evicted
}

///|
fn[V] NativeImageCache::remove(
  self : NativeImageCache[V],
  source : String,
) -> V? {
  self.remove_without_release(source)
}

///|
fn[V] NativeImageCache::take_all(self : NativeImageCache[V]) -> Array[V] {
  let values : Array[V] = []
  for _, entry in self.entries {
    values.push(entry.value)
  }
  self.entries.clear()
  self.total_bytes = 0L
  self.clock = 0L
  values
}

///|
priv struct NativeFailedImageCache {
  entries : Map[String, Bool]
  last_used : Map[String, Int64]
  mut clock : Int64
  capacity : Int32
}

///|
fn NativeFailedImageCache::new(
  capacity~ : Int32 = native_failed_image_cache_capacity_default,
) -> NativeFailedImageCache {
  {
    entries: Map([]),
    last_used: Map([]),
    clock: 0L,
    capacity: if capacity > 0 {
      capacity
    } else {
      0
    },
  }
}

///|
fn NativeFailedImageCache::length(self : NativeFailedImageCache) -> Int32 {
  self.entries.length()
}

///|
fn NativeFailedImageCache::capacity(self : NativeFailedImageCache) -> Int32 {
  self.capacity
}

///|
fn NativeFailedImageCache::get(
  self : NativeFailedImageCache,
  source : String,
) -> Bool? {
  match self.entries.get(source) {
    None => None
    Some(failed) => {
      self.clock = self.clock + 1L
      self.last_used[source] = self.clock
      Some(failed)
    }
  }
}

///|
fn NativeFailedImageCache::oldest_key(self : NativeFailedImageCache) -> String? {
  let mut oldest : String? = None
  let mut oldest_tick = 0L
  for source, _ in self.entries {
    let tick = match self.last_used.get(source) {
      Some(value) => value
      None => 0L
    }
    match oldest {
      None => {
        oldest = Some(source)
        oldest_tick = tick
      }
      Some(_) =>
        if tick < oldest_tick {
          oldest = Some(source)
          oldest_tick = tick
        }
    }
  }
  oldest
}

///|
fn NativeFailedImageCache::set(
  self : NativeFailedImageCache,
  source : String,
) -> Array[String] {
  let evicted : Array[String] = []
  self.clock = self.clock + 1L
  self.entries[source] = true
  self.last_used[source] = self.clock
  while self.length() > self.capacity() {
    match self.oldest_key() {
      None => break
      Some(oldest) => {
        self.entries.remove(oldest)
        self.last_used.remove(oldest)
        evicted.push(oldest)
      }
    }
  }
  evicted
}

///|
fn NativeFailedImageCache::remove(
  self : NativeFailedImageCache,
  source : String,
) -> Unit {
  self.last_used.remove(source)
  self.entries.remove(source)
}

///|
fn NativeFailedImageCache::clear(self : NativeFailedImageCache) -> Unit {
  self.entries.clear()
  self.last_used.clear()
  self.clock = 0L
}
