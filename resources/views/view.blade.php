@extends('layouts.view')
@section('content')
<div class="tv-viewport">
    <div class="tv-stage">
        <div class="tv-stage-header">
            @include('layouts.include.tvheader')
        </div>

        <div class="tv-stage-body">
            <div class="mySlidesContainer is-active">
                <div class="mySlidesText-container">
                    <span class="mySlidesText" id="mySlidesText">
                        <div class="slide-title slideTitle"></div>
                        <div class="slideContent"></div>
                    </span>
                </div>
                <div class="mySlidesImage-container">
                    <div class="w-100 slide-images"></div>
                </div>
            </div>
            <div id="qrcode" class="qrcode"></div>
        </div>

        <div class="tv-stage-ticker">
            <div class="tv-ticker">
                <span class="tv-ticker-label"><i class="bi bi-info-circle-fill"></i> Info</span>
                <div class="tv-ticker-marquee">
                    <marquee>
                        @if ($tv_marquee != NULL)
                            {{ $tv_marquee }}
                        @else
                            Ovo su slova koja trče
                        @endif
                    </marquee>
                </div>
            </div>
        </div>
    </div>
</div>
@endsection
