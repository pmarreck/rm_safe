// One object changes location. Moving it never copies or discards its contents.
export function sampleFile(name, contents) {
  let location = 'folder'
  return {
    name, contents,
    get location() { return location },
    moveTo(destination) { location = destination }
  }
}
