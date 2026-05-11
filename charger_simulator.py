#!/usr/bin/env python3
"""
EV Charger Data Simulator - Generates realistic charger sensor data
Simulates:
- Voltage fluctuations (220-240V AC)
- Current draw over time (0-32A)
- Power calculations
- Energy accumulation
- Battery SOC changes
- Charger temperature
- Real charging curves
"""

import asyncio
import json
import math
from datetime import datetime
from dataclasses import dataclass, asdict
from enum import Enum
from typing import Optional


class ChargerStatus(Enum):
    IDLE = "idle"
    STANDBY = "standby"
    CHARGING = "charging"
    CHARGING_PAUSED = "charging_paused"
    CHARGING_COMPLETE = "charging_complete"
    ERROR = "error"
    DISCONNECTED = "disconnected"


@dataclass
class ChargerData:
    """Real-time EV charger sensor data"""
    device_id: str
    timestamp: str
    
    # Electrical measurements
    voltage: float  # AC voltage (V)
    current: float  # Current draw (A)
    phase_a_voltage: float  # Phase A voltage
    phase_b_voltage: float  # Phase B voltage
    phase_c_voltage: float  # Phase C voltage
    phase_a_current: float  # Phase A current
    phase_b_current: float  # Phase B current
    phase_c_current: float  # Phase C current
    frequency: float  # Grid frequency (Hz)
    
    # Calculated power
    power_kw: float  # Power consumption (kW)
    reactive_power_kvar: float  # Reactive power (kVAr)
    power_factor: float  # Power factor (0-1)
    
    # Charging session data
    energy_kwh: float  # Total energy delivered (kWh)
    session_time_minutes: float  # Session duration (minutes)
    
    # Vehicle data
    soc: float  # State of charge (%)
    battery_voltage: float  # Vehicle battery voltage (V)
    battery_current: float  # Battery charging current (A)
    
    # Temperature monitoring
    charger_temp_c: float  # Charger temperature (°C)
    cable_temp_c: float  # Cable temperature (°C)
    ambient_temp_c: float  # Ambient temperature (°C)
    
    # Status and safety
    status: str  # Current charger status
    connector_locked: bool  # Connector connection status
    vehicle_connected: bool  # Vehicle connected status
    ground_fault_detected: bool  # Safety check
    earth_fault_current_ma: float  # Ground fault current (mA)
    
    # Efficiency
    efficiency_percent: float  # Charging efficiency %
    
    def to_json(self) -> str:
        """Convert to JSON"""
        return json.dumps(asdict(self), indent=2)
    
    def to_dict(self) -> dict:
        """Convert to dictionary"""
        data = asdict(self)
        data['status'] = data['status']  # Keep as string, not enum
        return data


class EVChargerSimulator:
    """Simulates realistic EV charger behavior"""
    
    def __init__(self, device_id: str = "CHARGER_001", grid_voltage: float = 230.0):
        self.device_id = device_id
        self.grid_voltage = grid_voltage
        self.is_charging = False
        self.charging_start_time = None
        
        # Session data
        self.session_time = 0.0  # minutes
        self.total_energy = 0.0  # kWh
        self.current_soc = 20.0  # Start at 20% battery
        self.target_soc = 80.0  # Charge to 80%
        
        # Temperature
        self.charger_temp = 25.0  # Room temperature
        self.cable_temp = 25.0
        self.ambient_temp = 25.0
        
        # Simulation parameters
        self.update_interval = 1.0  # seconds
        self.max_charge_current = 16.0  # 16A standard
        self.efficiency = 0.92  # 92% charging efficiency
        
        # Voltage noise (simulate grid fluctuations)
        self.voltage_noise = 0
        self.current_noise = 0
    
    def _update_voltage(self) -> float:
        """Simulate voltage fluctuation"""
        self.voltage_noise += (0.2 if self.voltage_noise < 2 else -0.1)
        self.voltage_noise = max(-2, min(2, self.voltage_noise))  # Clamp noise
        voltage = self.grid_voltage + self.voltage_noise
        return max(200, min(250, voltage))  # Clamp to valid range
    
    def _update_current(self, elapsed_time: float) -> float:
        """
        Simulate realistic charging current curve.
        - Start: ramp up current
        - Middle: constant current
        - End: taper current as battery fills
        """
        if not self.is_charging:
            return 0.0
        
        # Calculate charging phase
        charging_duration = 240  # minutes until full charge
        phase = min(elapsed_time / charging_duration, 1.0)
        
        if phase < 0.05:  # Ramp up (first 12 minutes)
            current = self.max_charge_current * (phase / 0.05)
        elif phase < 0.85:  # Constant current
            current = self.max_charge_current
        else:  # Taper (last 36 minutes)
            taper_phase = (phase - 0.85) / 0.15
            current = self.max_charge_current * (1.0 - taper_phase * 0.8)
        
        # Add noise
        self.current_noise = 0.05 * math.sin(elapsed_time * 0.1)
        current += self.current_noise
        
        return max(0, min(self.max_charge_current, current))
    
    def _update_soc(self, current: float, dt: float) -> float:
        """
        Update state of charge based on current and time.
        SOC increases as energy is delivered.
        """
        if not self.is_charging or current < 0.5:
            return self.current_soc
        
        # Battery capacity (assume 60 kWh vehicle)
        battery_capacity_kwh = 60.0
        
        # Calculate energy added
        voltage = self.grid_voltage + self.voltage_noise
        power_kw = (voltage * current) / 1000.0 * self.efficiency / 1000.0  # Convert W to kW
        energy_added = power_kw * (dt / 3600.0)  # kWh
        
        # Update total energy and SOC
        self.total_energy += energy_added
        soc_increase = (energy_added / battery_capacity_kwh) * 100.0
        
        new_soc = min(self.current_soc + soc_increase, 100.0)
        return new_soc
    
    def _update_temperature(self, current: float, dt: float) -> tuple:
        """Simulate temperature changes"""
        if not self.is_charging:
            # Cool down
            self.charger_temp = max(25.0, self.charger_temp - 0.5)
            self.cable_temp = max(25.0, self.cable_temp - 0.5)
        else:
            # Heat up based on current
            power_loss_w = (current ** 2) * 2  # Resistance losses
            temp_rise = (power_loss_w / 500.0) * (dt / 60.0)  # Scale for update frequency
            
            self.charger_temp = min(65.0, self.charger_temp + temp_rise * 0.7)
            self.cable_temp = min(60.0, self.cable_temp + temp_rise * 0.6)
        
        return self.charger_temp, self.cable_temp
    
    def _split_phases(self, voltage: float, current: float) -> tuple:
        """Simulate 3-phase power distribution"""
        # Assume balanced 3-phase (240V / sqrt(3) = 138V per phase)
        phase_voltage = voltage / math.sqrt(3)
        phase_current = current / 3.0  # Balanced across 3 phases
        
        # Add small phase shifts
        phase_a_v = phase_voltage + 2.0
        phase_b_v = phase_voltage - 1.0
        phase_c_v = phase_voltage - 1.0
        
        phase_a_c = phase_current + 0.1
        phase_b_c = phase_current - 0.05
        phase_c_c = phase_current - 0.05
        
        return (phase_a_v, phase_b_v, phase_c_v, phase_a_c, phase_b_c, phase_c_c)
    
    async def start_charging(self, target_soc: float = 80.0):
        """Start a charging session"""
        self.is_charging = True
        self.charging_start_time = datetime.now()
        self.session_time = 0.0
        self.total_energy = 0.0
        self.target_soc = target_soc
        self.charger_temp = 25.0
        self.cable_temp = 25.0
        print(f"🔌 Charging started - Target SOC: {target_soc}%")
    
    def stop_charging(self):
        """Stop the charging session"""
        self.is_charging = False
        print(f"⏹️  Charging stopped - Total Energy: {self.total_energy:.3f} kWh, Final SOC: {self.current_soc:.1f}%")
    
    def get_data(self) -> ChargerData:
        """Get current charger data"""
        elapsed = self.session_time
        
        # Get current measurements
        voltage = self._update_voltage()
        current = self._update_current(elapsed)
        
        # Get phases
        phase_a_v, phase_b_v, phase_c_v, phase_a_c, phase_b_c, phase_c_c = self._split_phases(voltage, current)
        
        # Update SOC and energy
        dt = self.update_interval
        self.current_soc = self._update_soc(current, dt)
        self.session_time += dt / 60.0  # Convert to minutes
        
        # Update temperatures
        charger_temp, cable_temp = self._update_temperature(current, dt)
        
        # Calculate power
        power_kw = (voltage * current) / 1000.0
        reactive_power = power_kw * 0.2  # Assume 0.2 reactive power
        power_factor = 0.98
        
        # Vehicle battery simulation
        battery_voltage = 300.0 + (self.current_soc / 100.0) * 50.0  # 300-350V
        battery_current = current * 0.9  # Slightly less due to losses
        
        # Ground fault detection (simulate 1% fault probability)
        import random
        has_ground_fault = (random.random() < 0.01) if self.is_charging else False
        
        # Efficiency
        if power_kw > 0:
            efficiency = 90 + random.uniform(-2, 2)
        else:
            efficiency = 100
        
        return ChargerData(
            device_id=self.device_id,
            timestamp=datetime.now().isoformat(),
            voltage=round(voltage, 2),
            current=round(current, 2),
            phase_a_voltage=round(phase_a_v, 2),
            phase_b_voltage=round(phase_b_v, 2),
            phase_c_voltage=round(phase_c_v, 2),
            phase_a_current=round(phase_a_c, 2),
            phase_b_current=round(phase_b_c, 2),
            phase_c_current=round(phase_c_c, 2),
            frequency=50.0,  # Europe
            power_kw=round(power_kw, 3),
            reactive_power_kvar=round(reactive_power, 3),
            power_factor=power_factor,
            energy_kwh=round(self.total_energy, 3),
            session_time_minutes=round(self.session_time, 1),
            soc=round(self.current_soc, 1),
            battery_voltage=round(battery_voltage, 1),
            battery_current=round(battery_current, 2),
            charger_temp_c=round(charger_temp, 1),
            cable_temp_c=round(cable_temp, 1),
            ambient_temp_c=self.ambient_temp,
            status=ChargerStatus.CHARGING.value if self.is_charging else ChargerStatus.IDLE.value,
            connector_locked=self.is_charging,
            vehicle_connected=self.is_charging,
            ground_fault_detected=has_ground_fault,
            earth_fault_current_ma=0.5 if has_ground_fault else 0.0,
            efficiency_percent=round(efficiency, 1),
        )


# Demo and testing
async def demo_simulator():
    """Demonstrate the charger simulator"""
    print("\n" + "="*70)
    print("🔌 EV CHARGER DATA SIMULATOR DEMO")
    print("="*70 + "\n")
    
    charger = EVChargerSimulator(device_id="DEMO_CHARGER_001")
    
    # Start charging
    await charger.start_charging(target_soc=80.0)
    
    # Simulate 30 seconds of charging (30 data points)
    print("📊 Simulating 30 seconds of charging data:\n")
    for i in range(30):
        data = charger.get_data()
        
        # Print every 5 updates
        if i % 5 == 0:
            print(f"Timestamp: {data.timestamp}")
            print(f"  Voltage: {data.voltage}V | Current: {data.current}A | Power: {data.power_kw}kW")
            print(f"  Energy: {data.energy_kwh}kWh | SOC: {data.soc}% | Charger Temp: {data.charger_temp_c}°C")
            print()
        
        await asyncio.sleep(0.1)  # Simulate 1 second real time at 10x speed
    
    charger.stop_charging()
    
    print("✅ Demo complete!")
    print("\nUse this simulator in your Flutter app for realistic testing:")
    print("  1. Import: from charger_simulator import EVChargerSimulator")
    print("  2. Create: charger = EVChargerSimulator()")
    print("  3. Call: data = charger.get_data()")
    print("  4. Send: Send data to WebSocket endpoint")


if __name__ == "__main__":
    asyncio.run(demo_simulator())
