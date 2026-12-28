<div class="tv-header">
    <div class="tv-header-logo">
        <img class="tv_logo" src="{{ asset('assets/img/logo.png') }}" alt="Logo">
    </div>
    <div class="tv-header-title">Синдикат српске полиције1</div>
    <div class="tv-header-meta">
        {{ Str::lat2cyr(Str::datenames(date('N'))) }}<br>
        <span class="datecont">{{ date('d.m.Y') }}</span>&nbsp;&nbsp;<span class="timecont">{{ date('H:i') }}</span>
    </div>
    <div class="tv-header-weather">
        <span class="tv-weather-place weather-place"></span>
        <span class="tv-weather-desc weather-desc"></span>
        <span class="tv-weather-degreece weather-degreece"></span>
        <span class="tv-weather-icon weather-icon"></span>
    </div>
</div>
