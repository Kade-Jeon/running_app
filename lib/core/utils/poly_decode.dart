library;

class PolyDecode {
  List<List<double>> decode(String encoded, {int accuracy = 5}) {
    final factor = 1.0 / accuracy;
    final len = encoded.length;
    var index = 0;
    var lat = 0;
    var lng = 0;
    final array = <List<double>>[];

    while (index < len) {
      var b = 0;
      var shift = 0;
      var result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      array.add([lat * factor, lng * factor]);
    }
    return array;
  }
}
