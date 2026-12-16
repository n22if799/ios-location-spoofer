package main

import (
	"encoding/hex"
	"testing"

	pb "golocationspoofer/pb"
	"google.golang.org/protobuf/proto"
)

func TestDeserializeRealRequest(t *testing.T) {
	requestBytes, _ := hex.DecodeString("0001000a656e2d3030315f3030310013636f6d2e6170706c652e6c6f636174696f6e64000a32362e322e3233433535000000020000000002000000")

	arpc := ArpcDeserialize(requestBytes)
	if arpc == nil {
		t.Fatal("Failed to deserialize ARPC")
	}

	t.Logf("ARPC payload size: %d bytes", len(arpc.Payload))
	t.Logf("Version: %s", arpc.Version)
	t.Logf("Locale: %s", arpc.Locale)
	t.Logf("AppIdentifier: %s", arpc.AppIdentifier)
	t.Logf("OsVersion: %s", arpc.OsVersion)
	t.Logf("FunctionId: %d", arpc.FunctionId)

	wloc := &pb.AppleWLoc{}
	if err := proto.Unmarshal(arpc.Payload, wloc); err != nil {
		t.Fatalf("Failed to unmarshal protobuf: %v", err)
	}

	t.Logf("Number of wifi devices: %d", len(wloc.WifiDevices))

	if len(wloc.WifiDevices) == 0 {
		t.Logf("WifiDevices slice is empty or nil")
	} else {
		for i, device := range wloc.WifiDevices {
			t.Logf("Device %d: BSSID=%s", i, device.GetBssid())
		}
	}
}

func TestFullRoundTrip(t *testing.T) {
	requestBytes, _ := hex.DecodeString("0001000a656e2d3030315f3030310013636f6d2e6170706c652e6c6f636174696f6e64000a32362e322e3233433535000000020000000002000000")

	arpc := ArpcDeserialize(requestBytes)
	if arpc == nil {
		t.Fatal("Failed to deserialize ARPC")
	}

	wloc := &pb.AppleWLoc{}
	if err := proto.Unmarshal(arpc.Payload, wloc); err != nil {
		t.Fatalf("Failed to unmarshal protobuf: %v", err)
	}

	if len(wloc.WifiDevices) == 0 {
		// The captured request is a bare ARPC envelope with an empty payload:
		// zero WiFi devices is valid. Verify framing only and return early.
		t.Logf("No wifi devices in sample request; verifying response framing only")
		initialBytes, _ := hex.DecodeString("0001000000010000")
		responseBytes, err := SerializeProto(wloc, initialBytes)
		if err != nil {
			t.Fatalf("Failed to serialize: %v", err)
		}
		if responseBytes[0] != 0x00 || responseBytes[1] != 0x01 {
			t.Errorf("First 2 bytes should be 0x0001, got: %x", responseBytes[:2])
		}
		// Framing: magic 8B + 2-byte big-endian payload length at bytes 8..9.
		payloadLen := int(responseBytes[8])<<8 | int(responseBytes[9])
		if payloadLen != len(responseBytes)-10 {
			t.Errorf("Payload length mismatch: embedded=%d, actual=%d", payloadLen, len(responseBytes)-10)
		}
		return
	}

	lat := IntFromCoord(51.510420)
	lon := IntFromCoord(-3.218306)
	horizontalAccuracy := int64(39)
	verticalAccuracy := int64(1000)
	altitude := int64(530)
	unknownValue4 := int64(3)
	motionActivityType := int64(63)
	motionActivityConfidence := int64(467)

	for i, device := range wloc.WifiDevices {
		t.Logf("Spoofing BSSID: %s (index %d)", device.GetBssid(), i)
		if device.Location == nil {
			device.Location = &pb.Location{}
		}
		device.Location.Latitude = &lat
		device.Location.Longitude = &lon
		device.Location.HorizontalAccuracy = &horizontalAccuracy
		device.Location.VerticalAccuracy = &verticalAccuracy
		device.Location.Altitude = &altitude
		device.Location.UnknownValue4 = &unknownValue4
		device.Location.MotionActivityType = &motionActivityType
		device.Location.MotionActivityConfidence = &motionActivityConfidence
	}

	wloc.NumCellResults = nil
	wloc.NumWifiResults = nil
	wloc.DeviceType = nil

	initialBytes, _ := hex.DecodeString("0001000000010000")
	responseBytes, err := SerializeProto(wloc, initialBytes)
	if err != nil {
		t.Fatalf("Failed to serialize: %v", err)
	}

	t.Logf("Request had %d wifi devices", len(wloc.WifiDevices))
	t.Logf("Response bytes: %x", responseBytes)
	t.Logf("Response length: %d bytes", len(responseBytes))

	if responseBytes[0] != 0x00 || responseBytes[1] != 0x01 {
		t.Errorf("First 2 bytes should be 0x0001, got: %x", responseBytes[:2])
	}

	// Framing: magic 8B + 2-byte big-endian payload length at bytes 8..9.
	payloadLen := int(responseBytes[8])<<8 | int(responseBytes[9])
	t.Logf("Embedded payload length: %d bytes", payloadLen)
	t.Logf("Total response length: %d bytes", len(responseBytes))

	if payloadLen != len(responseBytes)-10 {
		t.Errorf("Payload length mismatch: embedded=%d, actual=%d", payloadLen, len(responseBytes)-10)
	}
}

func TestCoordinateEncoding(t *testing.T) {
	lat := IntFromCoord(51.510420)
	lon := IntFromCoord(-3.218306)

	t.Logf("Lat 51.510420 -> %d", lat)
	t.Logf("Lon -3.218306 -> %d", lon)

	latZigzag := encodeZigzag(lat)
	lonZigzag := encodeZigzag(lon)

	t.Logf("Lat zigzag: %d (0x%x)", latZigzag, latZigzag)
	t.Logf("Lon zigzag: %d (0x%x)", lonZigzag, lonZigzag)

	latVarint := appendVarint(make([]byte, 0), latZigzag)
	lonVarint := appendVarint(make([]byte, 0), lonZigzag)

	t.Logf("Lat varint hex: %s", hex.EncodeToString(latVarint))
	t.Logf("Lon varint hex: %s", hex.EncodeToString(lonVarint))
}

func TestFieldPresence(t *testing.T) {
	wloc := &pb.AppleWLoc{
		WifiDevices: []*pb.WifiDevice{
			{
				Bssid: "aa:bb:cc:dd:ee:ff",
				Location: &pb.Location{
					Latitude:  p64(5151042000),
					Longitude: p64(-321830600),
				},
			},
		},
	}

	wloc.NumCellResults = nil
	wloc.NumWifiResults = nil
	wloc.DeviceType = nil

	protoBytes, _ := proto.Marshal(wloc)
	t.Logf("With nil fields: %d bytes", len(protoBytes))
	t.Logf("Hex: %x", protoBytes)

	wloc3 := &pb.AppleWLoc{
		WifiDevices: []*pb.WifiDevice{
			{
				Bssid: "aa:bb:cc:dd:ee:ff",
				Location: &pb.Location{
					Latitude:  p64(5151042000),
					Longitude: p64(-321830600),
				},
			},
		},
	}

	protoBytes3, _ := proto.Marshal(wloc3)
	t.Logf("Without setting fields: %d bytes", len(protoBytes3))
	t.Logf("Hex: %x", protoBytes3)
}


func TestRewriteLocationInjectsMetadata(t *testing.T) {
	out, modified := rewriteLocation(nil, 123456, -789012)

	loc := &pb.Location{}
	if err := proto.Unmarshal(out, loc); err != nil {
		t.Fatalf("Failed to unmarshal rewritten location: %v", err)
	}
	if loc.Latitude == nil || *loc.Latitude != 123456 {
		t.Fatalf("latitude not rewritten: %v", loc.Latitude)
	}
	if loc.Longitude == nil || *loc.Longitude != -789012 {
		t.Fatalf("longitude not rewritten: %v", loc.Longitude)
	}
	if loc.HorizontalAccuracy == nil || *loc.HorizontalAccuracy != 39 {
		t.Fatalf("horizontal accuracy not injected: %v", loc.HorizontalAccuracy)
	}
	if loc.VerticalAccuracy == nil || *loc.VerticalAccuracy != 1000 {
		t.Fatalf("vertical accuracy not injected: %v", loc.VerticalAccuracy)
	}
	if loc.Altitude == nil || *loc.Altitude != 530 {
		t.Fatalf("altitude not injected: %v", loc.Altitude)
	}
	if modified != 8 {
		t.Fatalf("expected 8 modified/injected fields, got %d", modified)
	}
}

func TestRewriteAppleWLocRewritesCellTowers(t *testing.T) {
	lat := int64(123456)
	lon := int64(-789012)

	wloc := &pb.AppleWLoc{
		WifiDevices: []*pb.WifiDevice{
			{Bssid: "aa:bb:cc:dd:ee:01", Location: &pb.Location{Latitude: p64(5151042000), Longitude: p64(-321830600)}},
		},
		CellTowerResponse: []*pb.CellTower{
			{
				Mcc:      420,
				Mnc:      1,
				CellId:   1234567,
				TacId:    31001,
				Location: &pb.Location{Latitude: p64(5151042000), Longitude: p64(-321830600)},
			},
			{
				// 基站无 Location:应注入完整 Location
				Mcc:    420,
				Mnc:    3,
				CellId: 7654321,
			},
		},
	}

	payload, err := proto.Marshal(wloc)
	if err != nil {
		t.Fatalf("marshal failed: %v", err)
	}

	newPayload, wifiModified, cellCount := rewriteAppleWLocCoords(payload, lat, lon)
	if cellCount != 2 {
		t.Fatalf("expected 2 cell towers processed, got %d", cellCount)
	}
	if wifiModified < 2 {
		t.Fatalf("expected at least 2 wifi lat/lon fields rewritten, got %d", wifiModified)
	}

	out := &pb.AppleWLoc{}
	if err := proto.Unmarshal(newPayload, out); err != nil {
		t.Fatalf("unmarshal rewritten payload failed: %v", err)
	}

	if len(out.CellTowerResponse) != 2 {
		t.Fatalf("expected 2 cell towers in output, got %d", len(out.CellTowerResponse))
	}

	first := out.CellTowerResponse[0]
	if first.Mcc != 420 || first.Mnc != 1 {
		t.Fatalf("mcc/mnc must be preserved, got %d/%d", first.Mcc, first.Mnc)
	}
	if first.CellId != 1234567 || first.TacId != 31001 {
		t.Fatalf("cell identity must be preserved, got cellId=%d tac=%d", first.CellId, first.TacId)
	}
	if first.Location == nil || first.Location.Latitude == nil || *first.Location.Latitude != lat {
		t.Fatalf("cell tower location latitude not rewritten")
	}
	if first.Location.Longitude == nil || *first.Location.Longitude != lon {
		t.Fatalf("cell tower location longitude not rewritten")
	}
	if first.Location.HorizontalAccuracy == nil || *first.Location.HorizontalAccuracy != 39 {
		t.Fatalf("cell tower horizontal accuracy not injected")
	}

	second := out.CellTowerResponse[1]
	if second.Location == nil || second.Location.Latitude == nil || *second.Location.Latitude != lat {
		t.Fatalf("missing cell tower location not injected")
	}
	if second.CellId != 7654321 || second.Mnc != 3 {
		t.Fatalf("second cell identity must be preserved, got cellId=%d mnc=%d", second.CellId, second.Mnc)
	}

	// WiFi 侧同时仍被改写
	if len(out.WifiDevices) != 1 || out.WifiDevices[0].Location == nil ||
		out.WifiDevices[0].Location.Latitude == nil || *out.WifiDevices[0].Location.Latitude != lat {
		t.Fatalf("wifi device location not rewritten alongside cell towers")
	}
}
