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
</head>
<body class="m-0 p-0">
    <div id="app" class="m-0 p-0">
        @yield('content')
    </div>
    <script src="{{ asset('assets/js/jquery.min.js') }}"></script>
</body>
</html>
