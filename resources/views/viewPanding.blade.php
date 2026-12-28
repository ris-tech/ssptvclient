@extends('layouts.viewPanding')
@section('content')
<div class="tv-pending-wrapper">
    <div class="tv-pending-card">
        <div class="pending-icon">
            <i class="bi bi-database-fill-gear"></i>
        </div>
        <h1>Подаци се преузимају</h1>
        <p>Молимо сачекајте – садржај за овај екран се тренутно преузима.</p>
        <div class="progress" role="progressbar" aria-valuenow="100" aria-valuemin="0" aria-valuemax="100">
            <div class="progress-bar progress-bar-striped progress-bar-animated" style="width: 100%"></div>
        </div>
    </div>
</div>
<script>
    setTimeout(() => {
        window.location = window.location;
    }, 5000);
</script>
@endsection
