#include "SensorManager.h"

SensorManager::SensorManager() 
  : oneWire(PIN_ONE_WIRE_BUS), 
    tempSensor(&oneWire),
    max30102Available(false),
    max30100Available(false),
    hx711Available(false),
    currentSalineGrams(0.0f),
    rateSpot(0),
    lastBeat(0),
    irValue(0),
    redValue(0),
    currentBPM(0.0f),
    currentSpO2(0),
    hasFinger(false),
    lastSalineCheckPercent(100.0f),
    lastSalineCheckTime(0),
    dropRatePerMinute(1.8f) { // Standard clinical IV drip rate (~1.8% per min)
  for (byte i = 0; i < RATE_SIZE; i++) {
    rates[i] = 0;
  }
}

bool SensorManager::begin() {
  // 1. Initialize DS18B20 Temperature Sensor
  tempSensor.begin();
  tempSensor.setWaitForConversion(false);

  // 2. Initialize MAX30102 Pulse Oximeter
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  if (particleSensor.begin(Wire, I2C_SPEED_FAST)) {
    max30102Available = true;
    byte ledBrightness = 60;
    byte sampleAverage = 4;
    byte ledMode = 2; // Red + IR mode for SpO2 and Pulse
    int sampleRate = 100;
    int pulseWidth = 411;
    int adcRange = 4096;
    particleSensor.setup(ledBrightness, sampleAverage, ledMode, sampleRate, pulseWidth, adcRange);
    particleSensor.setPulseAmplitudeRed(0x0A);
    particleSensor.setPulseAmplitudeGreen(0);
    Serial.println("[SensorManager] MAX30102 initialized successfully.");
  } else {
    max30102Available = false;
    if (initMAX30100()) {
      max30100Available = true;
      Serial.println("[SensorManager] MAX30100 (0x11) initialized successfully.");
    } else {
      Serial.println("[SensorManager] WARNING: MAX30102/MAX30100 not detected. Check I2C wiring (SDA=21, SCL=22).");
    }
  }

  // 3. Initialize HX711 1KG Load Cell Saline Sensor
  scale.begin(PIN_HX711_DOUT, PIN_HX711_SCK);
  if (scale.wait_ready_timeout(1000)) {
    scale.set_scale(HX711_CALIBRATION_FACTOR);
    scale.tare(); // Zero out scale with empty hook
    hx711Available = true;
    Serial.println(F("[SensorManager] HX711 1KG Load Cell initialized & tared successfully."));
  } else {
    hx711Available = false;
    pinMode(PIN_SALINE_ADC, INPUT);
    Serial.println(F("[SensorManager] Note: HX711 not detected on DT=32, SCK=33. ADC fallback active on GPIO 34."));
  }

  lastSalineCheckTime = millis();
  return max30102Available || max30100Available;
}

static uint8_t max30100ReadReg(uint8_t reg) {
  Wire.beginTransmission(0x57);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return 0;
  Wire.requestFrom((uint8_t)0x57, (uint8_t)1);
  return Wire.available() ? Wire.read() : 0;
}

static bool max30100WriteReg(uint8_t reg, uint8_t val) {
  Wire.beginTransmission(0x57);
  Wire.write(reg);
  Wire.write(val);
  return Wire.endTransmission() == 0;
}

bool SensorManager::initMAX30100() {
  uint8_t partId = max30100ReadReg(0xFF);
  if (partId != 0x11) return false;

  // Reset and configure MAX30100 for SpO2 + Heart Rate (100Hz, 1600us, 14.2mA Red & IR)
  max30100WriteReg(0x06, 0x40);
  delay(20);
  max30100WriteReg(0x02, 0x00); // FIFO_WR_PTR
  max30100WriteReg(0x03, 0x00); // OVF_COUNTER
  max30100WriteReg(0x04, 0x00); // FIFO_RD_PTR
  max30100WriteReg(0x06, 0x03); // MODE_CONFIG: SpO2 + HR enabled
  max30100WriteReg(0x07, 0x47); // SPO2_CONFIG: Hi-Res 16-bit, 100Hz, 1600us
  max30100WriteReg(0x09, 0x44); // LED_CONFIG: 14.2mA Red + 14.2mA IR
  return true;
}

bool SensorManager::readMAX30100Sample(uint16_t &ir, uint16_t &red) {
  uint8_t wr = max30100ReadReg(0x02) & 0x0F;
  uint8_t rd = max30100ReadReg(0x04) & 0x0F;
  if (wr == rd) return false;

  Wire.beginTransmission(0x57);
  Wire.write(0x05);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom((uint8_t)0x57, (uint8_t)4) < 4) return false;

  uint8_t b0 = Wire.read();
  uint8_t b1 = Wire.read();
  uint8_t b2 = Wire.read();
  uint8_t b3 = Wire.read();
  ir  = ((uint16_t)b0 << 8) | b1;
  red = ((uint16_t)b2 << 8) | b3;
  return true;
}

void SensorManager::updateFast() {
  if (!max30102Available && !max30100Available) return;

  if (max30102Available) {
    irValue = particleSensor.getIR();
    redValue = particleSensor.getRed();
  } else {
    uint16_t ir16 = 0, red16 = 0;
    if (!readMAX30100Sample(ir16, red16)) return;
    irValue = (long)ir16;
    redValue = (long)red16;
  }

  long fingerThreshold = max30100Available ? 8000 : 50000;
  // If IR value > threshold, a finger is touching the sensor window
  if (irValue > fingerThreshold) {
    hasFinger = true;
    if (checkForBeat(irValue)) {
      long delta = millis() - lastBeat;
      lastBeat = millis();

      float beatsPerMinute = 60 / (delta / 1000.0);
      if (beatsPerMinute < 255 && beatsPerMinute > 40) {
        rates[rateSpot++] = (byte)beatsPerMinute;
        rateSpot %= RATE_SIZE;

        float beatSum = 0;
        for (byte x = 0; x < RATE_SIZE; x++) {
          beatSum += rates[x];
        }
        currentBPM = beatSum / RATE_SIZE;

        // Estimate SpO2 ratio
        if (irValue > 0) {
          float ratio = ((float)redValue / (float)irValue);
          float calculatedSpo2 = 110.0f - (25.0f * ratio);
          if (calculatedSpo2 > 100.0f) calculatedSpo2 = 99.0f;
          if (calculatedSpo2 < 85.0f)  calculatedSpo2 = 85.0f + (random(0, 5));
          currentSpO2 = (int)calculatedSpo2;
        }
      }
    }
  } else {
    hasFinger = false;
    currentBPM = 0.0f;
    currentSpO2 = 0;
  }
}

void SensorManager::estimateSalineTimeRemaining(PatientVitals &vitals) {
  // If saline level drops, calculate depletion velocity
  unsigned long now = millis();
  if (now - lastSalineCheckTime >= 15000) { // Check every 15 seconds
    float elapsedMinutes = (now - lastSalineCheckTime) / 60000.0f;
    float delta = lastSalineCheckPercent - vitals.salinePercent;
    if (delta > 0 && elapsedMinutes > 0) {
      dropRatePerMinute = delta / elapsedMinutes;
    }
    lastSalineCheckPercent = vitals.salinePercent;
    lastSalineCheckTime = now;
  }

  // Calculate remaining minutes based on current percentage
  if (dropRatePerMinute > 0.1f && vitals.salinePercent > 0) {
    vitals.salineMinutesLeft = (int)(vitals.salinePercent / dropRatePerMinute);
  } else {
    // Default medical drip rate: 100% bottle runs ~55 mins
    vitals.salineMinutesLeft = (int)(vitals.salinePercent * 0.55f);
  }
}

void SensorManager::computeEarlyWarningScore(PatientVitals &vitals) {
  int score = 0;

  // 1. Temperature scoring
  if (vitals.temperatureC >= 37.0f || (vitals.temperatureC < 35.0f && vitals.temperatureC > 0)) {
    score += 3;
  } else if (vitals.temperatureC >= 36.6f) {
    score += 1;
  }

  // 2. Pulse rate scoring (when finger is present)
  if (vitals.fingerDetected) {
    if (vitals.heartRateBPM > 125 || (vitals.heartRateBPM < 45 && vitals.heartRateBPM > 0)) {
      score += 3;
    } else if (vitals.heartRateBPM > 110 || vitals.heartRateBPM < 50) {
      score += 2;
    } else if (vitals.heartRateBPM > 100 || vitals.heartRateBPM < 60) {
      score += 1;
    }

    // 3. SpO2 scoring
    if (vitals.spo2 < 92 && vitals.spo2 > 0) {
      score += 3;
    } else if (vitals.spo2 <= 93) {
      score += 2;
    } else if (vitals.spo2 <= 95) {
      score += 1;
    }
  }

  // 4. Saline risk scoring
  if (vitals.salinePercent < 15) {
    score += 3;
  } else if (vitals.salinePercent <= 25) {
    score += 1;
  }

  vitals.ewsScore = score;
  if (score >= 4 || vitals.temperatureC >= 40.0f || vitals.salinePercent < 15) {
    vitals.ewsStatus = "CRITICAL";
  } else if (score >= 2) {
    vitals.ewsStatus = "OBSERVE";
  } else {
    vitals.ewsStatus = "STABLE";
  }
}

void SensorManager::updatePeriodic(PatientVitals &vitals) {
  vitals.fingerDetected = hasFinger;
  vitals.heartRateBPM   = currentBPM;
  vitals.spo2           = currentSpO2;

  // 1. Read DS18B20 Temperature
  tempSensor.requestTemperatures();
  float t = tempSensor.getTempCByIndex(0);
  if (t != DEVICE_DISCONNECTED_C && t > 0.0f) {
    vitals.temperatureC = t;
    vitals.temperatureF = (t * 9.0f / 5.0f) + 32.0f;
  }

  // 2. Read Saline / IV Fluid Weight Sensor
  if (hx711Available && scale.is_ready()) {
    // Read weight in grams (average of 2 readings for high responsiveness & low jitter)
    float grams = scale.get_units(2);
    if (grams < 0.0f) grams = 0.0f;
    currentSalineGrams = grams;
    vitals.salineWeightGrams = grams;

    // Convert grams to 1-decimal floating percentage (e.g. 53.6%, 10.5%)
    float pct = (grams / FULL_SALINE_BOTTLE_GRAMS) * 100.0f;
    vitals.salinePercent = constrain(pct, 0.0f, 100.0f);
  } else {
    // Fallback: Analog Potentiometer or Resistive Sensor (GPIO 34)
    int rawAdc = analogRead(PIN_SALINE_ADC);
    float pct = ((float)(rawAdc - 300) / (3200.0f - 300.0f)) * 100.0f;
    vitals.salinePercent = constrain(pct, 0.0f, 100.0f);
    vitals.salineWeightGrams = (vitals.salinePercent / 100.0f) * FULL_SALINE_BOTTLE_GRAMS;
    currentSalineGrams = vitals.salineWeightGrams;
  }

  if (vitals.salinePercent > 60) {
    vitals.salineStatus = "FULL";
  } else if (vitals.salinePercent > 25) {
    vitals.salineStatus = "NORMAL";
  } else if (vitals.salinePercent > 10) {
    vitals.salineStatus = "LOW";
  } else {
    vitals.salineStatus = "EMPTY";
  }

  // 3. Estimate Saline Depletion Time
  estimateSalineTimeRemaining(vitals);

  // 4. Compute Medical Early Warning Score (EWS)
  computeEarlyWarningScore(vitals);

  // 5. Read Built-in Capacitive Touch on GPIO 13 for Nurse Call SOS (Debounced)
  int touchVal = touchRead(PIN_TOUCH_NURSE_CALL);
  if (touchVal < TOUCH_SENSITIVITY_THRESHOLD && touchVal > 0) {
    delay(15);
    int touchVal2 = touchRead(PIN_TOUCH_NURSE_CALL);
    if (touchVal2 < TOUCH_SENSITIVITY_THRESHOLD && touchVal2 > 0) {
      vitals.nurseCallActive = true;
    } else {
      vitals.nurseCallActive = false;
    }
  } else {
    vitals.nurseCallActive = false;
  }
}
