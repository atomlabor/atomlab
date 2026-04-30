module.exports = [
  {
    "type": "heading",
    "defaultValue": "ATOMLAB VANTAGE",
    "id": "heading_title"
  },
  {
    "type": "text",
    "defaultValue": "<style>body { background-color: #111111; color: #e0e0e0; font-family: 'Courier New', Courier, monospace; } .section { background-color: #1a1a1a; border: 1px solid #333; border-radius: 0px; box-shadow: inset 0 0 10px rgba(0,0,0,0.8); } h1, h2, h3 { color: #ffffff; text-transform: uppercase; letter-spacing: 2px; text-align: center; border-bottom: 1px solid #333; padding-bottom: 10px; } .component { border-bottom: 1px solid #222; } label { color: #aaaaaa; text-transform: uppercase; font-size: 12px; } .description { color: #666666; font-size: 11px; } input[type='text'] { background-color: #000000; color: #4af626; border: 1px solid #444; border-radius: 0px; font-family: monospace; } button.btn { background: linear-gradient(180deg, #222, #000); color: #4af626; border: 1px solid #4af626; border-radius: 0px; padding: 15px; width: 100%; font-weight: bold; letter-spacing: 2px; text-transform: uppercase; box-shadow: 0 4px 6px rgba(0,0,0,0.6); } .toggle input:checked + .toggle-button { background-color: #4af626; } .toggle .toggle-button { background-color: #333; border-radius: 0px; }</style>Configure your dashboard telemetry. Changes synchronize immediately."
  },
  {
    "type": "section",
    "items": [
      {
        "type": "heading",
        "defaultValue": "METEOROLOGICAL UPLINK"
      },
      {
        "type": "text",
        "defaultValue": "System uses native GPS coordinates to fetch localized atmospheric data."
      },
      {
        "type": "input",
        "messageKey": "OWM_API_KEY",
        "defaultValue": "",
        "label": "OpenWeatherMap API Key",
        "description": "Required for live weather telemetry. Obtain a free key at openweathermap.org.",
        "attributes": {
          "placeholder": "Enter 32-char API Key",
          "type": "text"
        }
      },
      {
        "type": "toggle",
        "messageKey": "USE_METRIC",
        "label": "USE METRIC SYSTEM",
        "defaultValue": true,
        "description": "Enabled: Celsius & km/h. Disabled: Fahrenheit & mph."
      }
    ]
  },
  {
    "type": "section",
    "items": [
      {
        "type": "heading",
        "defaultValue": "INTERFACE PREFERENCES"
      },
      {
        "type": "toggle",
        "messageKey": "VIBE_ON_DISCONNECT",
        "label": "SECURE LINK ALERTS",
        "defaultValue": true,
        "description": "Trigger haptic feedback when Bluetooth connection to the mainframe is lost."
      }
    ]
  },
  {
    "type": "submit",
    "defaultValue": "SYNCHRONIZE SYSTEM"
  }
];