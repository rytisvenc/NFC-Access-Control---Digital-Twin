# NFC-Access-Control---Digital-Twin

A digital twin prototype of an ESP32-based NFC access control system, developed using MATLAB, Simulink, and Stateflow.

## Overview

The system integrates an ESP32 microcontroller, PN532 NFC reader, KY-032 door sensor, SG90 servo motor, and LED indicators.

The digital twin communicates with the ESP32 via USB Serial and supports simulated NFC card taps using the `tap <UID>` command.

## Features

- NFC card tap simulation
- Door and lock-command state monitoring
- Green and red LED status visualization
- Stateflow-based door state monitoring
- Automatic relocking timer diagnostics
- Door-open-too-long detection
- USB communication timeout detection
- Interactive MATLAB control panel
- Automated simulation tests

## Validation

15 automated synthetic scenario tests passed:

- 5 initial observer tests
- 7 Observer V2 tests
- 3 USB communication tests

- <img width="1409" height="680" alt="NFC_USB_Observer_V2_slx" src="https://github.com/user-attachments/assets/defc1fa0-f741-416b-816f-807e4a435e21" />


These results validate the selected simulation scenarios. Physical hardware integration is evaluated separately.

## Technologies

MATLAB R2026b, Simulink, Stateflow, ESP32, C++, USB Serial, NFC, HTTPS.
