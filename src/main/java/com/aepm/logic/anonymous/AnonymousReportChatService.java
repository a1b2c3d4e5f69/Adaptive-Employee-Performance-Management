package com.aepm.logic.anonymous;

import com.aepm.data.repository.AnonymousReportRepository;
import com.aepm.model.AnonymousReportMessage;
import com.aepm.util.PerformanceTimer;

import java.util.*;

public class AnonymousReportChatService {

    private final AnonymousReportRepository repository;


    public AnonymousReportChatService() {

        this(
                new AnonymousReportRepository()
        );
    }


    public AnonymousReportChatService(
            AnonymousReportRepository repository
    ) {

        this.repository =
                Objects.requireNonNull(
                        repository
                );
    }


    // =========================================================
    // EMPLOYEE SEND MESSAGE
    // =========================================================

    public AnonymousReportMessage sendEmployee(
            String reference,
            String content
    ) throws Exception {

        long performanceStart =
                PerformanceTimer.start();

        try {

            AnonymousReportMessage result =
                    repository.sendEmployeeMessage(
                            AnonymousReportingAccess
                                    .employee(),

                            AnonymousReportingAccess
                                    .reference(
                                            reference
                                    ),

                            AnonymousReportingAccess
                                    .required(
                                            content,
                                            "Message",
                                            5000
                                    )
                    );


            PerformanceTimer.stopMillis(
                    "Send Anonymous Message - Employee",
                    performanceStart
            );


            return result;

        } catch (Exception e) {

            PerformanceTimer.stopMillis(
                    "Send Anonymous Message - Employee - Failed",
                    performanceStart
            );

            throw e;
        }
    }


    // =========================================================
    // ADMIN SEND MESSAGE
    // =========================================================

    public AnonymousReportMessage sendAdministrator(
            UUID reportId,
            String content
    ) throws Exception {

        long performanceStart =
                PerformanceTimer.start();

        try {

            AnonymousReportMessage result =
                    repository.sendAdminMessage(
                            AnonymousReportingAccess
                                    .administrator(),

                            AnonymousReportingAccess
                                    .id(
                                            reportId
                                    ),

                            AnonymousReportingAccess
                                    .required(
                                            content,
                                            "Message",
                                            5000
                                    )
                    );


            PerformanceTimer.stopMillis(
                    "Send Anonymous Message - Administrator",
                    performanceStart
            );


            return result;

        } catch (Exception e) {

            PerformanceTimer.stopMillis(
                    "Send Anonymous Message - Administrator - Failed",
                    performanceStart
            );

            throw e;
        }
    }


    // =========================================================
    // EMPLOYEE MESSAGE HISTORY
    // =========================================================

    public List<AnonymousReportMessage> employeeHistory(
            String reference
    ) throws Exception {

        return repository.employeeMessages(
                AnonymousReportingAccess
                        .employee(),

                AnonymousReportingAccess
                        .reference(
                                reference
                        )
        );
    }


    // =========================================================
    // ADMIN MESSAGE HISTORY
    // =========================================================

    public List<AnonymousReportMessage> administratorHistory(
            UUID reportId
    ) throws Exception {

        return repository.adminMessages(
                AnonymousReportingAccess
                        .administrator(),

                AnonymousReportingAccess
                        .id(
                                reportId
                        )
        );
    }
}