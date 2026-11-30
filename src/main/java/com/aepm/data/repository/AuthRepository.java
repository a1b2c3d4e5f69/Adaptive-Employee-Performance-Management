package com.aepm.data.repository;

import com.aepm.config.AppConfig;
import com.aepm.data.supabase.SupabaseClient;

import com.aepm.model.AuthSession;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

public class AuthRepository {

    private final SupabaseClient supabaseClient;

    private final Gson gson;


    public AuthRepository() {

        supabaseClient =
                SupabaseClient.getInstance();

        gson =
                new Gson();
    }


    // =========================================================
    // LOGIN
    // =========================================================

    public AuthSession login(
            String email,
            String password
    ) throws Exception {

        String url =
                AppConfig.AUTH_URL
                        + "/token?grant_type=password";


        JsonObject requestBody =
                new JsonObject();


        requestBody.addProperty(
                "email",
                email
        );


        requestBody.addProperty(
                "password",
                password
        );


        HttpRequest request =
                supabaseClient
                        .createRequest(
                                url
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                requestBody
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "Invalid email or password."
                    )
            );
        }


        return parseAuthSession(
                response.body(),
                email
        );
    }


    // =========================================================
    // REFRESH SESSION
    // =========================================================

    public AuthSession refreshSession(
            String refreshToken
    ) throws Exception {

        if (
                refreshToken == null
                        || refreshToken.isBlank()
        ) {

            throw new IllegalArgumentException(
                    "Refresh token is missing."
            );
        }


        String url =
                AppConfig.AUTH_URL
                        + "/token?grant_type=refresh_token";


        JsonObject requestBody =
                new JsonObject();


        requestBody.addProperty(
                "refresh_token",
                refreshToken
        );


        HttpRequest request =
                supabaseClient
                        .createRequest(
                                url
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                requestBody
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "Unable to refresh login session."
                    )
            );
        }


        return parseAuthSession(
                response.body(),
                null
        );
    }


    // =========================================================
    // REGISTER
    // =========================================================

    public AuthSession signUp(
            String email,
            String password
    ) throws Exception {

        String url =
                AppConfig.AUTH_URL
                        + "/signup";


        JsonObject requestBody =
                new JsonObject();


        requestBody.addProperty(
                "email",
                email
        );


        requestBody.addProperty(
                "password",
                password
        );


        HttpRequest request =
                supabaseClient
                        .createRequest(
                                url
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                requestBody
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "Unable to create account."
                    )
            );
        }


        JsonObject json =
                JsonParser
                        .parseString(
                                response.body()
                        )
                        .getAsJsonObject();


        JsonObject authUser;


        if (
                json.has("user")
                        && !json.get("user").isJsonNull()
        ) {

            authUser =
                    json.getAsJsonObject(
                            "user"
                    );

        } else if (
                json.has("id")
                        && !json.get("id").isJsonNull()
        ) {

            authUser =
                    json;

        } else {

            throw new Exception(
                    "Unable to retrieve the created user."
            );
        }


        String userId =
                authUser
                        .get("id")
                        .getAsString();


        String userEmail =
                authUser.has("email")
                        && !authUser.get("email").isJsonNull()
                        ? authUser.get("email").getAsString()
                        : email;


        String accessToken =
                json.has("access_token")
                        && !json.get("access_token").isJsonNull()
                        ? json.get("access_token").getAsString()
                        : null;


        String refreshToken =
                json.has("refresh_token")
                        && !json.get("refresh_token").isJsonNull()
                        ? json.get("refresh_token").getAsString()
                        : null;


        return new AuthSession(
                accessToken,
                refreshToken,
                userId,
                userEmail
        );
    }


    // =========================================================
    // PASSWORD RECOVERY - SEND CODE
    // =========================================================

    public void requestPasswordReset(
            String email
    ) throws Exception {

        String url =
                AppConfig.AUTH_URL
                        + "/recover";


        JsonObject body =
                new JsonObject();


        body.addProperty(
                "email",
                email
        );


        HttpRequest request =
                supabaseClient
                        .createRequest(
                                url
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                body
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "Unable to send password recovery code."
                    )
            );
        }
    }


    // =========================================================
    // PASSWORD RECOVERY - VERIFY CODE
    // =========================================================

    public AuthSession verifyRecoveryCode(
            String email,
            String recoveryCode
    ) throws Exception {

        String url =
                AppConfig.AUTH_URL
                        + "/verify";


        JsonObject body =
                new JsonObject();


        body.addProperty(
                "email",
                email
        );


        body.addProperty(
                "token",
                recoveryCode
        );


        body.addProperty(
                "type",
                "recovery"
        );


        HttpRequest request =
                supabaseClient
                        .createRequest(
                                url
                        )
                        .POST(
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                body
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "The recovery code is invalid or has expired."
                    )
            );
        }


        return parseAuthSession(
                response.body(),
                email
        );
    }


    // =========================================================
    // UPDATE PASSWORD
    // =========================================================

    public void updatePassword(
            String accessToken,
            String newPassword
    ) throws Exception {

        String url =
                AppConfig.AUTH_URL
                        + "/user";


        JsonObject body =
                new JsonObject();


        body.addProperty(
                "password",
                newPassword
        );


        HttpRequest request =
                supabaseClient
                        .createAuthenticatedRequest(
                                url,
                                accessToken
                        )
                        .method(
                                "PUT",
                                HttpRequest.BodyPublishers.ofString(
                                        gson.toJson(
                                                body
                                        )
                                )
                        )
                        .build();


        HttpResponse<String> response =
                supabaseClient
                        .getHttpClient()
                        .send(
                                request,
                                HttpResponse.BodyHandlers.ofString()
                        );


        if (
                response.statusCode() < 200
                        || response.statusCode() >= 300
        ) {

            throw new Exception(
                    extractErrorMessage(
                            response.body(),
                            "Unable to change password."
                    )
            );
        }
    }


    // =========================================================
    // SESSION PARSER
    // =========================================================

    private AuthSession parseAuthSession(
            String responseBody,
            String fallbackEmail
    ) throws Exception {

        JsonObject json =
                JsonParser
                        .parseString(
                                responseBody
                        )
                        .getAsJsonObject();


        JsonObject authUser =
                null;


        if (
                json.has("user")
                        && !json.get("user").isJsonNull()
        ) {

            authUser =
                    json.getAsJsonObject(
                            "user"
                    );
        }


        if (authUser == null) {

            throw new Exception(
                    "Authentication response did not contain a user."
            );
        }


        String userId =
                authUser.has("id")
                        && !authUser.get("id").isJsonNull()
                        ? authUser.get("id").getAsString()
                        : null;


        String userEmail =
                authUser.has("email")
                        && !authUser.get("email").isJsonNull()
                        ? authUser.get("email").getAsString()
                        : fallbackEmail;


        String accessToken =
                json.has("access_token")
                        && !json.get("access_token").isJsonNull()
                        ? json.get("access_token").getAsString()
                        : null;


        String refreshToken =
                json.has("refresh_token")
                        && !json.get("refresh_token").isJsonNull()
                        ? json.get("refresh_token").getAsString()
                        : null;


        if (
                accessToken == null
                        || accessToken.isBlank()
        ) {

            throw new Exception(
                    "Authentication response did not contain an access token."
            );
        }


        return new AuthSession(
                accessToken,
                refreshToken,
                userId,
                userEmail
        );
    }


    // =========================================================
    // ERROR MESSAGE HELPER
    // =========================================================

    private String extractErrorMessage(
            String responseBody,
            String defaultMessage
    ) {

        try {

            JsonObject json =
                    JsonParser
                            .parseString(
                                    responseBody
                            )
                            .getAsJsonObject();


            if (
                    json.has("msg")
                            && !json.get("msg").isJsonNull()
            ) {

                return json
                        .get("msg")
                        .getAsString();
            }


            if (
                    json.has("message")
                            && !json.get("message").isJsonNull()
            ) {

                return json
                        .get("message")
                        .getAsString();
            }


            if (
                    json.has("error_description")
                            && !json.get("error_description").isJsonNull()
            ) {

                return json
                        .get("error_description")
                        .getAsString();
            }


            if (
                    json.has("error")
                            && !json.get("error").isJsonNull()
            ) {

                return json
                        .get("error")
                        .getAsString();
            }

        } catch (Exception ignored) {
        }


        return defaultMessage;
    }
}
