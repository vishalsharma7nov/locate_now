import CoreLocation
import Testing

@testable import location_coordinates

struct LocationRulesTests {

  @Test func authorizationStatusMapsToPermission() {
    #expect(permission(from: .notDetermined) == .denied)
    #expect(permission(from: .denied) == .deniedForever)
    #expect(permission(from: .restricted) == .restricted)
    #expect(permission(from: .authorizedWhenInUse) == .whileInUse)
    #expect(permission(from: .authorizedAlways) == .always)
  }

  @Test func accuracyMapsToCoreLocation() {
    #expect(LocationAccuracy.lowest.coreLocation == kCLLocationAccuracyThreeKilometers)
    #expect(LocationAccuracy.low.coreLocation == kCLLocationAccuracyKilometer)
    #expect(LocationAccuracy.balanced.coreLocation == kCLLocationAccuracyHundredMeters)
    #expect(LocationAccuracy.high.coreLocation == kCLLocationAccuracyNearestTenMeters)
    #expect(LocationAccuracy.best.coreLocation == kCLLocationAccuracyBest)
  }

  @Test func validFixKeepsAllValues() throws {
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 28.6139, longitude: 77.2090),
      altitude: 216, horizontalAccuracy: 5, verticalAccuracy: 3,
      course: 90, courseAccuracy: 10, speed: 2, speedAccuracy: 0.5,
      timestamp: Date(timeIntervalSince1970: 1_766_400_000))
    let p = try #require(fix.position)
    #expect(p.latitude == 28.6139)
    #expect(p.longitude == 77.2090)
    #expect(p.accuracyM == 5)
    #expect(p.altitudeM == 216)
    #expect(p.altitudeAccuracyM == 3)
    #expect(p.speedMps == 2)
    #expect(p.speedAccuracyMps == 0.5)
    #expect(p.headingDeg == 90)
    #expect(p.headingAccuracyDeg == 10)
    #expect(p.timestampMs == 1_766_400_000_000)
    #expect(p.isMocked == false)
  }

  @Test func negativeAccuraciesBecomeNil() throws {
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2),
      altitude: 10, horizontalAccuracy: 5, verticalAccuracy: -1,
      course: -1, courseAccuracy: -1, speed: -1, speedAccuracy: -1,
      timestamp: Date())
    let p = try #require(fix.position)
    #expect(p.altitudeM == nil)
    #expect(p.altitudeAccuracyM == nil)
    #expect(p.speedMps == nil)
    #expect(p.headingDeg == nil)
  }

  @Test func invalidHorizontalAccuracyIsDropped() {
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2),
      altitude: 0, horizontalAccuracy: -1, verticalAccuracy: -1, timestamp: Date())
    #expect(fix.position == nil)
  }
}
