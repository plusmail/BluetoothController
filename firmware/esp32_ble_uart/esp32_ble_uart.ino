/*
 * ESP32 BLE UART 테스트 펌웨어 (Nordic UART Service)
 *  - 앱에서 받은 데이터를 시리얼 모니터에 출력하고 "ECHO:" 를 붙여 되돌려 보냄
 *  - 앱 컨트롤 패널 기본 레이아웃 명령 처리
 *      1 / 0      : 내장 LED ON / OFF
 *      F B L R S  : 전진/후진/좌/우/정지 (시리얼 출력만)
 *      R1 / R0    : 릴레이 핀 ON / OFF
 *      P<0~255>   : LED 밝기 (PWM)
 * Arduino IDE > 보드: ESP32 Dev Module (ESP32 Arduino core 2.x / 3.x)
 */
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

#define DEVICE_NAME "ESP32-BLE-UART"
#define SERVICE_UUID "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
#define RX_UUID      "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"  // 앱 -> ESP32 (write)
#define TX_UUID      "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"  // ESP32 -> 앱 (notify)

#ifndef LED_BUILTIN
#define LED_BUILTIN 2
#endif
#define RELAY_PIN 4

BLECharacteristic *txChar;
bool connected = false;
String lineBuf;

void sendText(const String &s) {
  if (!connected) return;
  txChar->setValue((uint8_t *)s.c_str(), s.length());
  txChar->notify();
}

void handleCommand(String cmd) {
  cmd.trim();
  if (cmd.length() == 0) return;
  Serial.printf("CMD: %s\n", cmd.c_str());

  if (cmd == "1")       { digitalWrite(LED_BUILTIN, HIGH); sendText("LED ON\n"); }
  else if (cmd == "0")  { digitalWrite(LED_BUILTIN, LOW);  sendText("LED OFF\n"); }
  else if (cmd == "R1") { digitalWrite(RELAY_PIN, HIGH);   sendText("RELAY ON\n"); }
  else if (cmd == "R0") { digitalWrite(RELAY_PIN, LOW);    sendText("RELAY OFF\n"); }
  else if (cmd[0] == 'P') {
    int v = constrain(cmd.substring(1).toInt(), 0, 255);
    analogWrite(LED_BUILTIN, v);
    sendText("PWM " + String(v) + "\n");
  }
  else if (cmd == "F" || cmd == "B" || cmd == "L" || cmd == "R" || cmd == "S") {
    sendText("MOVE " + cmd + "\n");
  }
  else {
    sendText("ECHO:" + cmd + "\n");
  }
}

class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer *) override { connected = true; Serial.println("connected"); }
  void onDisconnect(BLEServer *s) override {
    connected = false;
    Serial.println("disconnected");
    s->getAdvertising()->start();  // 다시 광고 시작
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    String data = c->getValue().c_str();  // core 2.x(std::string) / 3.x(String) 모두 호환
    // HEX(바이너리) 데이터 확인용 출력
    Serial.print("RX HEX:");
    for (size_t i = 0; i < data.length(); i++) Serial.printf(" %02X", (uint8_t)data[i]);
    Serial.println();

    // 줄바꿈 없는 한 글자 명령(F/B/L/R/S 등)과 줄 단위 명령 모두 처리
    for (size_t i = 0; i < data.length(); i++) {
      char ch = data[i];
      if (ch == '\n' || ch == '\r') { handleCommand(lineBuf); lineBuf = ""; }
      else lineBuf += ch;
    }
    if (lineBuf.length() == 1 && strchr("FBLRS10", lineBuf[0])) { handleCommand(lineBuf); lineBuf = ""; }
    if (lineBuf.length() > 200) lineBuf = "";
  }
};

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  pinMode(RELAY_PIN, OUTPUT);

  BLEDevice::init(DEVICE_NAME);
  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());

  BLEService *service = server->createService(SERVICE_UUID);
  txChar = service->createCharacteristic(TX_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  txChar->addDescriptor(new BLE2902());

  BLECharacteristic *rxChar = service->createCharacteristic(
      RX_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  rxChar->setCallbacks(new RxCallbacks());

  service->start();
  BLEAdvertising *adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
  Serial.println("BLE UART ready: " DEVICE_NAME);
}

void loop() {
  delay(10);
}
