var Clay = require('@rebble/clay');

var clayConfig = require('./config.js');

var clay = new Clay(clayConfig);

var defaultAPIKey = 'DEIN_OPENWEATHERMAP_API_KEY';

function fetchWeather() {
  var storedKey = localStorage.getItem('OWM_API_KEY');
  var apiKey = (storedKey && storedKey.length > 5) ? storedKey : defaultAPIKey;
  
  var storedMetric = localStorage.getItem('USE_METRIC');
  var useMetric = (storedMetric === null || storedMetric === 'true');

  navigator.geolocation.getCurrentPosition(
    function(pos) {
      var sysLang = navigator.language || navigator.userLanguage || "en";
      var shortLang = sysLang.split('-')[0];
      var units = useMetric ? "metric" : "imperial";

      var url = 'https://api.openweathermap.org/data/2.5/weather?' +
                'lat=' + pos.coords.latitude +
                '&lon=' + pos.coords.longitude +
                '&units=' + units + 
                '&lang=' + shortLang + 
                '&appid=' + apiKey;

      var xhr = new XMLHttpRequest();
      xhr.onload = function () {
        if (this.readyState === 4 && this.status === 200) {
          var json = JSON.parse(this.responseText);
          var tempUnit = useMetric ? "°C" : "°F";
          var temperature = Math.round(json.main.temp) + tempUnit;

          var windSpeed;
          var windUnit;
          if (useMetric) {
            windSpeed = Math.round(json.wind.speed * 3.6); // m/s zu km/h
            windUnit = "km/h";
          } else {
            windSpeed = Math.round(json.wind.speed);
            windUnit = "mph";
          }
          
          var windString = "W: " + windSpeed + windUnit;

          var dictionary = {
            'TEMPERATURE': temperature,
            'WIND': windString
          };

          Pebble.sendAppMessage(dictionary,
            function(e) { console.log('ATOMLAB: Weather telemetry synced.'); },
            function(e) { console.log('ATOMLAB: Sync failed.'); }
          );
        }
      };
      xhr.open('GET', url);
      xhr.send();
    },
    function(err) { console.log('ATOMLAB: GPS unavailable.'); },
    { timeout: 15000, maximumAge: 60000 }
  );
}

Pebble.addEventListener('webviewclosed', function(e) {
  if (e && !e.response) return;
  
  console.log('ATOMLAB: Settings updated, re-syncing...');
  fetchWeather();
});

Pebble.addEventListener('ready', function(e) {
  console.log('ATOMLAB: System ready.');
  fetchWeather();
});

Pebble.addEventListener('appmessage', function(e) {
  fetchWeather();
});