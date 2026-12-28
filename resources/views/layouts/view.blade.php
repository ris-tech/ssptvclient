<!doctype html>
<html lang="{{ str_replace('_', '-', app()->getLocale()) }}">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="csrf-token" content="{{ csrf_token() }}">
    <title>{{ config('app.name', 'SSP TV Client') }}</title>

    <link rel="preconnect" href="https://fonts.bunny.net">
    <link href="https://fonts.bunny.net/css?family=inter:400,500,600,700,800&display=swap" rel="stylesheet">

    <link rel="stylesheet" href="{{ asset('assets/css/bootstrap.min.css') }}" />
    <link rel="stylesheet" href="{{ asset('assets/css/bootstrap-icons.min.css') }}" />
    <link rel="stylesheet" href="{{ asset('assets/css/view.css') }}?v={{ filemtime(public_path('assets/css/view.css')) }}" />

    <script src="{{ asset('assets/js/bootstrap.bundle.min.js') }}"></script>
    <script src="{{ asset('assets/js/qrcode.js') }}"></script>
    <script>
        window.tvLocationId = '{{$tvs->location_id}}';
        window.tvLocationName = '{{$tvs->location->city}}';
        window.getWeatherData = '{{route("tv.getWeatherData")}}';
        window.csrf_token = '{{csrf_token() }}';
        window.weatherIconPath = "{{asset('assets/img/weather')}}";
        window.getNewData = '{{route("getNewData")}}';
        window.getCurrentSlide = '{{route("getCurrentSlide")}}';
        window.slideIds = '{{$slideIds}}';
        window.getUpdatedData = '{{route("getUpdatedData")}}';
        window.maintenanceUrl = '{{route("maintenance")}}';
        window.imgPath = "{{asset('assets/img')}}";
        window.appVersion = '{{ \App\Support\AppVersion::current() }}';
    </script>
</head>
<body class="m-0 p-0">
    <div class="onlinebar bg-success"></div>
    <div class="updateBar bg-success text-light">
        Ажурирано
    </div>
    <div class="maintenanceOverlay text-center text-light" style="display:none;">
        <div class="position-absolute top-50 start-50 translate-middle">
            <div class="spinner-border" style="width:4rem;height:4rem;" role="status"></div>
            <div class="fs-1 fw-bold mt-4">Ажурирање је у току…</div>
            <div class="fs-5 mt-2">Молимо сачекајте – страница ће се аутоматски поново учитати.</div>
        </div>
    </div>
    <div id="app" class="m-0 p-0">
        <main class="p-0 m-0">
            <div class="container-fluid m-0 p-0">
                @yield('content')
            </div>
        </main>
    </div>
    <script src="{{ asset('assets/js/jquery.min.js') }}"></script>
    <script src="{{ asset('assets/js/tv.js') }}?v={{ filemtime(public_path('assets/js/tv.js')) }}"></script>
</body>
</html>
